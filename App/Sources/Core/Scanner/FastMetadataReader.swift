import Foundation

/// High-speed native binary metadata reader for MP3 (ID3v2/ID3v1 + Xing/VBRI/CBR),
/// FLAC (STREAMINFO/VORBIS_COMMENT/PICTURE), WAV (RIFF fmt/data/INFO), and M4A/MP4 (moov/ilst).
/// Automatically falls back to `AVFoundationMetadataReader` for exotic or unrecognized files.
public struct FastMetadataReader: MetadataReader {
    private let fallback = AVFoundationMetadataReader()

    private static let gb18030Encoding = String.Encoding(
        rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        )
    )

    public init() {}

    public func readMetadata(from url: URL) async throws -> ExtractedMetadata {
        let ext = url.pathExtension.lowercased()
        if let fast = parseNative(url: url, ext: ext) {
            return fast
        }
        return try await fallback.readMetadata(from: url)
    }

    private func parseNative(url: URL, ext: String) -> ExtractedMetadata? {
        switch ext {
        case "mp3":
            return parseMP3(url: url)
        case "flac":
            return parseFLAC(url: url)
        case "wav":
            return parseWAV(url: url)
        case "m4a", "alac", "aac":
            return parseMP4(url: url)
        default:
            return nil
        }
    }

    // MARK: - Filename Fallback

    private func parseFilenameFallback(url: URL) -> (artist: String?, title: String) {
        let stem = url.deletingPathExtension().lastPathComponent
        let parts = stem.components(separatedBy: " - ")
        if parts.count >= 2 {
            let artist = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let title = parts.dropFirst().joined(separator: " - ").trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty {
                return (artist.isEmpty ? nil : artist, title)
            }
        }
        return (nil, stem)
    }

    private func parseLeadingFourDigitYear(_ str: String) -> Int? {
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 4 else { return nil }
        let digits = trimmed.prefix(4)
        guard let year = Int(digits), (1900...2100).contains(year) else { return nil }
        return year
    }

    private func parseLeadingInt(_ str: String) -> Int? {
        let firstPart = str.split(separator: "/").first.map(String.init) ?? str
        guard let val = Int(firstPart.trimmingCharacters(in: .whitespacesAndNewlines)), val > 0 else {
            return nil
        }
        return val
    }

    // MARK: - POSIX Low-Level Read Helpers

    private func openFileDescriptor(_ url: URL) -> (fd: Int32, fileSize: Int64)? {
        let fd = url.path.withCString { Darwin.open($0, O_RDONLY) }
        guard fd >= 0 else { return nil }
        var st = stat()
        guard Darwin.fstat(fd, &st) == 0, st.st_size > 0 else {
            Darwin.close(fd)
            return nil
        }
        return (fd, Int64(st.st_size))
    }

    private func preadBytes(fd: Int32, offset: Int64, length: Int) -> [UInt8]? {
        guard length > 0 else { return [] }
        var buf = [UInt8](repeating: 0, count: length)
        var totalRead = 0
        while totalRead < length {
            let n = buf.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return Darwin.pread(fd, base.advanced(by: totalRead), length - totalRead, off_t(offset + Int64(totalRead)))
            }
            if n <= 0 { break }
            totalRead += n
        }
        if totalRead == 0 { return nil }
        if totalRead < length {
            buf.removeLast(length - totalRead)
        }
        return buf
    }

    @inline(__always)
    private func readUInt16BE(_ b: [UInt8], _ off: Int) -> UInt16 {
        (UInt16(b[off]) << 8) | UInt16(b[off + 1])
    }

    @inline(__always)
    private func readUInt16LE(_ b: [UInt8], _ off: Int) -> UInt16 {
        UInt16(b[off]) | (UInt16(b[off + 1]) << 8)
    }

    @inline(__always)
    private func readUInt32BE(_ b: [UInt8], _ off: Int) -> UInt32 {
        (UInt32(b[off]) << 24)
            | (UInt32(b[off + 1]) << 16)
            | (UInt32(b[off + 2]) << 8)
            | UInt32(b[off + 3])
    }

    @inline(__always)
    private func readUInt32LE(_ b: [UInt8], _ off: Int) -> UInt32 {
        UInt32(b[off])
            | (UInt32(b[off + 1]) << 8)
            | (UInt32(b[off + 2]) << 16)
            | (UInt32(b[off + 3]) << 24)
    }

    @inline(__always)
    private func readSynchsafe32(_ b: [UInt8], _ off: Int) -> Int {
        ((Int(b[off] & 0x7F)) << 21)
            | ((Int(b[off + 1] & 0x7F)) << 14)
            | ((Int(b[off + 2] & 0x7F)) << 7)
            | Int(b[off + 3] & 0x7F)
    }

    // MARK: - MP3 Parser (ID3v2 + ID3v1 + Xing/VBRI/CBR)

    private func parseMP3(url: URL) -> ExtractedMetadata? {
        guard let (fd, fileSize) = openFileDescriptor(url) else { return nil }
        defer { Darwin.close(fd) }

        var title: String?
        var artist: String?
        var albumArtist: String?
        var album: String?
        var year: Int?
        var trackNumber: Int?
        var discNumber: Int?
        var artworkData: Data?

        var audioStartOffset: Int64 = 0

        guard let header10 = preadBytes(fd: fd, offset: 0, length: min(10, Int(fileSize))),
              header10.count >= 4 else {
            return nil
        }

        // Parse ID3v2 if present
        if header10.count == 10,
           header10[0] == 0x49, header10[1] == 0x44, header10[2] == 0x33 { // "ID3"
            let majorVersion = header10[3]
            let flags = header10[5]
            let tagSize = readSynchsafe32(header10, 6)
            let hasFooter = (majorVersion == 4) && ((flags & 0x10) != 0)
            let totalTagBytes = 10 + tagSize + (hasFooter ? 10 : 0)

            // Guard against corrupted gigantic tag claims
            if tagSize > 0 && Int64(totalTagBytes) < fileSize && tagSize <= 24 * 1024 * 1024 {
                audioStartOffset = Int64(totalTagBytes)
                if let tagPayload = preadBytes(fd: fd, offset: 10, length: tagSize) {
                    parseID3v2Payload(
                        tagPayload,
                        majorVersion: majorVersion,
                        flags: flags,
                        title: &title,
                        artist: &artist,
                        albumArtist: &albumArtist,
                        album: &album,
                        year: &year,
                        trackNumber: &trackNumber,
                        discNumber: &discNumber,
                        artworkData: &artworkData
                    )
                }
            }
        }

        // Probe first MPEG frame + Xing/Info/VBRI header (read up to 16 KB past ID3v2)
        let probeLen = min(16_384, Int(max(0, fileSize - audioStartOffset)))
        guard probeLen >= 4,
              let audioProbe = preadBytes(fd: fd, offset: audioStartOffset, length: probeLen) else {
            return nil
        }

        guard let mpegInfo = parseMPEGFrameInfo(probe: audioProbe, audioStartOffset: audioStartOffset, fileSize: fileSize, fd: fd) else {
            return nil
        }

        // Fallback to ID3v1 at EOF if title or artist is still missing
        if (title == nil || artist == nil || album == nil), fileSize >= 128 {
            if let tail = preadBytes(fd: fd, offset: fileSize - 128, length: 128),
               tail.count == 128,
               tail[0] == 0x54, tail[1] == 0x41, tail[2] == 0x47 { // "TAG"
                if title == nil { title = decodeID3v1String(tail[3..<33]) }
                if artist == nil { artist = decodeID3v1String(tail[33..<63]) }
                if album == nil { album = decodeID3v1String(tail[63..<93]) }
                if year == nil, let yStr = decodeID3v1String(tail[93..<97]) {
                    year = parseLeadingFourDigitYear(yStr)
                }
                if trackNumber == nil, tail[125] == 0, tail[126] > 0 {
                    trackNumber = Int(tail[126])
                }
            }
        }

        let (fallbackArtist, fallbackTitle) = parseFilenameFallback(url: url)
        let finalTitle = title ?? fallbackTitle
        let finalArtist = artist ?? fallbackArtist ?? ""
        let finalAlbumArtist = albumArtist ?? finalArtist

        return ExtractedMetadata(
            title: finalTitle,
            artist: finalArtist,
            albumArtist: finalAlbumArtist,
            album: album ?? "",
            year: year,
            trackNumber: trackNumber,
            discNumber: discNumber,
            duration: mpegInfo.duration,
            codec: ".mp3",
            sampleRate: mpegInfo.sampleRate,
            bitDepth: nil,
            bitrate: mpegInfo.bitrate,
            channels: mpegInfo.channels,
            embeddedArtworkData: artworkData
        )
    }

    private func parseID3v2Payload(
        _ rawPayload: [UInt8],
        majorVersion: UInt8,
        flags: UInt8,
        title: inout String?,
        artist: inout String?,
        albumArtist: inout String?,
        album: inout String?,
        year: inout Int?,
        trackNumber: inout Int?,
        discNumber: inout Int?,
        artworkData: inout Data?
    ) {
        let isGlobalUnsync = (flags & 0x80) != 0 && majorVersion < 4
        let data: [UInt8] = isGlobalUnsync ? deunsynchronize(rawPayload) : rawPayload
        var pos = 0

        // Skip extended header if present
        if (flags & 0x40) != 0 && data.count >= 4 {
            let extSize = (majorVersion == 4) ? readSynchsafe32(data, 0) : Int(readUInt32BE(data, 0))
            if majorVersion == 4 {
                pos += extSize
            } else {
                pos += 4 + extSize
            }
        }

        let headerLen = (majorVersion == 2) ? 6 : 10

        while pos + headerLen <= data.count {
            // Padding starts with 0x00
            if data[pos] == 0 { break }

            let frameId: String
            let frameSize: Int
            var frameFlags2: UInt8 = 0

            if majorVersion == 2 {
                frameId = String(bytes: data[pos..<(pos + 3)], encoding: .ascii) ?? ""
                frameSize = (Int(data[pos + 3]) << 16) | (Int(data[pos + 4]) << 8) | Int(data[pos + 5])
            } else {
                frameId = String(bytes: data[pos..<(pos + 4)], encoding: .ascii) ?? ""
                if majorVersion == 4 {
                    frameSize = readSynchsafe32(data, pos + 4)
                } else {
                    frameSize = Int(readUInt32BE(data, pos + 4))
                }
                frameFlags2 = data[pos + 9]
            }

            pos += headerLen
            guard frameSize > 0, pos + frameSize <= data.count else { break }

            var frameStart = pos
            let frameEnd = pos + frameSize
            pos = frameEnd

            // Handle ID3v2.4 per-frame unsync / data length indicator
            var frameSlice: ArraySlice<UInt8>
            if majorVersion == 4 && ((frameFlags2 & 0x01) != 0 || (frameFlags2 & 0x02) != 0) {
                if (frameFlags2 & 0x01) != 0, frameEnd - frameStart >= 4 {
                    frameStart += 4
                }
                if (frameFlags2 & 0x02) != 0 {
                    let unsynced = deunsynchronize(Array(data[frameStart..<frameEnd]))
                    frameSlice = unsynced[...]
                } else {
                    frameSlice = data[frameStart..<frameEnd]
                }
            } else {
                frameSlice = data[frameStart..<frameEnd]
            }

            switch frameId {
            case "TIT2", "TT2":
                if title == nil { title = decodeID3TextFrame(frameSlice) }
            case "TPE1", "TP1":
                if artist == nil { artist = decodeID3TextFrame(frameSlice) }
            case "TPE2", "TP2":
                if albumArtist == nil { albumArtist = decodeID3TextFrame(frameSlice) }
            case "TALB", "TAL":
                if album == nil { album = decodeID3TextFrame(frameSlice) }
            case "TYER", "TDRC", "TYE":
                if year == nil, let str = decodeID3TextFrame(frameSlice) {
                    year = parseLeadingFourDigitYear(str)
                }
            case "TRCK", "TRK":
                if trackNumber == nil, let str = decodeID3TextFrame(frameSlice) {
                    trackNumber = parseLeadingInt(str)
                }
            case "TPOS", "TPA":
                if discNumber == nil, let str = decodeID3TextFrame(frameSlice) {
                    discNumber = parseLeadingInt(str)
                }
            case "APIC":
                if artworkData == nil {
                    artworkData = decodeAPICFrame(frameSlice)
                }
            case "PIC":
                if artworkData == nil {
                    artworkData = decodePICFrame(frameSlice)
                }
            default:
                break
            }
        }
    }

    private func deunsynchronize(_ bytes: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var i = 0
        while i < bytes.count {
            out.append(bytes[i])
            if bytes[i] == 0xFF, i + 1 < bytes.count, bytes[i + 1] == 0x00 {
                i += 2
            } else {
                i += 1
            }
        }
        return out
    }

    private func decodeID3TextFrame(_ slice: ArraySlice<UInt8>) -> String? {
        guard let encodingByte = slice.first else { return nil }
        let body = slice.dropFirst()
        guard !body.isEmpty else { return nil }

        let decoded: String?
        switch encodingByte {
        case 0: // ISO-8859-1 (often GB18030 or UTF-8 in Chinese MP3s)
            decoded = decodeLegacyBytes(body)
        case 1: // UTF-16 with BOM
            decoded = decodeUTF16(body, defaultBigEndian: false)
        case 2: // UTF-16BE without BOM
            decoded = decodeUTF16(body, defaultBigEndian: true)
        case 3: // UTF-8
            decoded = String(bytes: trimTrailingNulls(body), encoding: .utf8)
        default:
            decoded = String(bytes: trimTrailingNulls(body), encoding: .utf8)
        }

        let trimmed = decoded?
            .replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed?.isEmpty == false) ? trimmed : nil
    }

    private func decodeLegacyBytes(_ bytes: ArraySlice<UInt8>) -> String? {
        let clean = trimTrailingNulls(bytes)
        guard !clean.isEmpty else { return nil }
        var isASCII = true
        for b in clean where b >= 0x80 {
            isASCII = false
            break
        }
        if isASCII {
            return String(decoding: clean, as: UTF8.self)
        }
        // Try UTF-8 first, then GB18030 (very common in Chinese MP3 tags), then ISO-8859-1
        if let utf8 = String(bytes: clean, encoding: .utf8) {
            return utf8
        }
        if let gb = String(bytes: clean, encoding: Self.gb18030Encoding) {
            return gb
        }
        return String(bytes: clean, encoding: .isoLatin1)
    }

    private func decodeID3v1String(_ bytes: ArraySlice<UInt8>) -> String? {
        let raw = bytes.prefix { $0 != 0 }
        guard !raw.isEmpty else { return nil }
        let str = decodeLegacyBytes(raw)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (str?.isEmpty == false) ? str : nil
    }

    private func decodeUTF16(_ bytes: ArraySlice<UInt8>, defaultBigEndian: Bool) -> String? {
        var b = Array(bytes)
        while b.count >= 2 && b[b.count - 1] == 0 && b[b.count - 2] == 0 {
            b.removeLast(2)
        }
        guard !b.isEmpty else { return nil }
        let data = Data(b)
        if b.count >= 2 {
            if b[0] == 0xFF && b[1] == 0xFE {
                return String(data: data.dropFirst(2), encoding: .utf16LittleEndian)
            }
            if b[0] == 0xFE && b[1] == 0xFF {
                return String(data: data.dropFirst(2), encoding: .utf16BigEndian)
            }
        }
        return String(data: data, encoding: defaultBigEndian ? .utf16BigEndian : .utf16LittleEndian)
    }

    private func trimTrailingNulls(_ bytes: ArraySlice<UInt8>) -> ArraySlice<UInt8> {
        var end = bytes.endIndex
        while end > bytes.startIndex && bytes[bytes.index(before: end)] == 0 {
            end = bytes.index(before: end)
        }
        return bytes[bytes.startIndex..<end]
    }

    private func decodeAPICFrame(_ slice: ArraySlice<UInt8>) -> Data? {
        guard slice.count > 4 else { return nil }
        let start = slice.startIndex
        let encoding = slice[start]
        var idx = start + 1

        // Skip null-terminated MIME type
        while idx < slice.endIndex && slice[idx] != 0 {
            idx += 1
        }
        guard idx + 2 < slice.endIndex else { return nil }
        idx += 1 // skip null terminator
        idx += 1 // skip picture type byte

        // Skip null-terminated description
        if encoding == 1 || encoding == 2 {
            while idx + 1 < slice.endIndex {
                if slice[idx] == 0 && slice[idx + 1] == 0 {
                    idx += 2
                    break
                }
                idx += 2
            }
        } else {
            while idx < slice.endIndex && slice[idx] != 0 {
                idx += 1
            }
            if idx < slice.endIndex { idx += 1 }
        }

        guard idx < slice.endIndex else { return nil }
        let imgSlice = slice[idx..<slice.endIndex]
        return imgSlice.count >= 16 ? Data(imgSlice) : nil
    }

    private func decodePICFrame(_ slice: ArraySlice<UInt8>) -> Data? {
        guard slice.count > 6 else { return nil }
        let start = slice.startIndex
        let encoding = slice[start]
        var idx = start + 5 // encoding(1) + format(3) + picType(1)

        if encoding == 1 || encoding == 2 {
            while idx + 1 < slice.endIndex {
                if slice[idx] == 0 && slice[idx + 1] == 0 {
                    idx += 2
                    break
                }
                idx += 2
            }
        } else {
            while idx < slice.endIndex && slice[idx] != 0 {
                idx += 1
            }
            if idx < slice.endIndex { idx += 1 }
        }

        guard idx < slice.endIndex else { return nil }
        let imgSlice = slice[idx..<slice.endIndex]
        return imgSlice.count >= 16 ? Data(imgSlice) : nil
    }

    private struct MPEGInfo {
        let duration: Double
        let sampleRate: Int
        let channels: Int
        let bitrate: Int
    }

    private static let mpeg1Layer3Bitrates = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0]
    private static let mpeg2Layer3Bitrates = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0]
    private static let mpeg1SampleRates = [44100, 48000, 32000, 0]
    private static let mpeg2SampleRates = [22050, 24000, 16000, 0]
    private static let mpeg25SampleRates = [11025, 12000, 8000, 0]

    private func parseMPEGFrameInfo(probe: [UInt8], audioStartOffset: Int64, fileSize: Int64, fd: Int32) -> MPEGInfo? {
        let limit = probe.count - 4
        guard limit >= 0 else { return nil }

        for i in 0...limit {
            guard probe[i] == 0xFF, (probe[i + 1] & 0xE0) == 0xE0 else { continue }

            let versionBits = (probe[i + 1] >> 3) & 0x03
            let layerBits = (probe[i + 1] >> 1) & 0x03
            let bitrateIdx = Int((probe[i + 2] >> 4) & 0x0F)
            let sampleRateIdx = Int((probe[i + 2] >> 2) & 0x03)
            let padding = Int((probe[i + 2] >> 1) & 0x01)
            let channelMode = (probe[i + 3] >> 6) & 0x03

            // Require valid MPEG version (not 1), Layer III (layerBits == 1), valid bitrate & sample rate
            guard versionBits != 1, layerBits == 1, bitrateIdx > 0, bitrateIdx < 15, sampleRateIdx < 3 else {
                continue
            }

            let isMPEG1 = (versionBits == 3)
            let sampleRate: Int
            if versionBits == 3 {
                sampleRate = Self.mpeg1SampleRates[sampleRateIdx]
            } else if versionBits == 2 {
                sampleRate = Self.mpeg2SampleRates[sampleRateIdx]
            } else {
                sampleRate = Self.mpeg25SampleRates[sampleRateIdx]
            }
            let bitrate = isMPEG1 ? Self.mpeg1Layer3Bitrates[bitrateIdx] : Self.mpeg2Layer3Bitrates[bitrateIdx]
            guard sampleRate > 0, bitrate > 0 else { continue }

            let samplesPerFrame = isMPEG1 ? 1152 : 576
            let frameLength = (samplesPerFrame / 8) * (bitrate * 1000) / sampleRate + padding
            guard frameLength >= 24 else { continue }

            // Verify second frame sync when within probe to avoid false sync positives
            if i + frameLength + 2 <= probe.count {
                let next0 = probe[i + frameLength]
                let next1 = probe[i + frameLength + 1]
                if next0 != 0xFF || (next1 & 0xE0) != 0xE0 {
                    continue
                }
            }

            let channels = (channelMode == 3) ? 1 : 2
            let frameStartOffset = audioStartOffset + Int64(i)

            // Check Xing / Info VBR header
            let sideInfoSize = isMPEG1 ? (channels == 1 ? 17 : 32) : (channels == 1 ? 9 : 17)
            let xingPos = i + 4 + sideInfoSize
            if xingPos + 12 <= probe.count {
                let isXing = (probe[xingPos] == 0x58 && probe[xingPos + 1] == 0x69 && probe[xingPos + 2] == 0x6E && probe[xingPos + 3] == 0x67)
                let isInfo = (probe[xingPos] == 0x49 && probe[xingPos + 1] == 0x6E && probe[xingPos + 2] == 0x66 && probe[xingPos + 3] == 0x6F)
                if isXing || isInfo {
                    let xingFlags = readUInt32BE(probe, xingPos + 4)
                    if (xingFlags & 0x01) != 0 {
                        let totalFrames = readUInt32BE(probe, xingPos + 8)
                        if totalFrames > 0 {
                            let duration = Double(totalFrames) * Double(samplesPerFrame) / Double(sampleRate)
                            let audioBytes = max(1, fileSize - frameStartOffset)
                            let avgBitrate = duration > 0 ? Int(Double(audioBytes) * 8.0 / duration / 1000.0) : bitrate
                            return MPEGInfo(duration: duration, sampleRate: sampleRate, channels: channels, bitrate: max(avgBitrate, 1))
                        }
                    }
                }
            }

            // Check VBRI header
            let vbriPos = i + 4 + 32
            if vbriPos + 18 <= probe.count,
               probe[vbriPos] == 0x56, probe[vbriPos + 1] == 0x42, probe[vbriPos + 2] == 0x52, probe[vbriPos + 3] == 0x49 {
                let totalFrames = readUInt32BE(probe, vbriPos + 14)
                if totalFrames > 0 {
                    let duration = Double(totalFrames) * Double(samplesPerFrame) / Double(sampleRate)
                    let audioBytes = max(1, fileSize - frameStartOffset)
                    let avgBitrate = duration > 0 ? Int(Double(audioBytes) * 8.0 / duration / 1000.0) : bitrate
                    return MPEGInfo(duration: duration, sampleRate: sampleRate, channels: channels, bitrate: max(avgBitrate, 1))
                }
            }

            // CBR calculation (subtract trailing 128B ID3v1 tag if present)
            var trailingTagBytes: Int64 = 0
            if fileSize >= 128,
               let tail3 = preadBytes(fd: fd, offset: fileSize - 128, length: 3),
               tail3.count == 3, tail3[0] == 0x54, tail3[1] == 0x41, tail3[2] == 0x47 {
                trailingTagBytes = 128
            }
            let audioBytes = max(0, fileSize - frameStartOffset - trailingTagBytes)
            let duration = Double(audioBytes) * 8.0 / Double(bitrate * 1000)
            guard duration.isFinite && duration > 0 else { return nil }
            return MPEGInfo(duration: duration, sampleRate: sampleRate, channels: channels, bitrate: bitrate)
        }

        return nil
    }

    // MARK: - FLAC Parser (STREAMINFO + VORBIS_COMMENT + PICTURE)

    private func parseFLAC(url: URL) -> ExtractedMetadata? {
        guard let (fd, fileSize) = openFileDescriptor(url) else { return nil }
        defer { Darwin.close(fd) }

        guard let magic = preadBytes(fd: fd, offset: 0, length: 4),
              magic.count == 4,
              magic[0] == 0x66, magic[1] == 0x4C, magic[2] == 0x61, magic[3] == 0x43 else { // "fLaC"
            return nil
        }

        var offset: Int64 = 4
        var sampleRate: Int?
        var channels: Int?
        var bitDepth: Int?
        var duration: Double = 0

        var title: String?
        var artist: String?
        var albumArtist: String?
        var album: String?
        var year: Int?
        var trackNumber: Int?
        var discNumber: Int?
        var artworkData: Data?
        var hasFrontCover = false

        var isLast = false
        var blockCount = 0

        while !isLast && offset + 4 <= fileSize && blockCount < 64 {
            blockCount += 1
            guard let hdr = preadBytes(fd: fd, offset: offset, length: 4), hdr.count == 4 else { break }
            offset += 4

            isLast = (hdr[0] & 0x80) != 0
            let blockType = hdr[0] & 0x7F
            let blockLen = (Int(hdr[1]) << 16) | (Int(hdr[2]) << 8) | Int(hdr[3])
            guard blockLen >= 0, offset + Int64(blockLen) <= fileSize else { break }

            switch blockType {
            case 0: // STREAMINFO
                if blockLen >= 34, let info = preadBytes(fd: fd, offset: offset, length: 34), info.count == 34 {
                    let sr = (Int(info[10]) << 12) | (Int(info[11]) << 4) | (Int(info[12]) >> 4)
                    let ch = ((Int(info[12]) >> 1) & 0x07) + 1
                    let bps = (((Int(info[12]) & 0x01) << 4) | (Int(info[13]) >> 4)) + 1
                    let totalSamples = (UInt64(info[13] & 0x0F) << 32)
                        | (UInt64(info[14]) << 24)
                        | (UInt64(info[15]) << 16)
                        | (UInt64(info[16]) << 8)
                        | UInt64(info[17])
                    if sr > 0 {
                        sampleRate = sr
                        channels = ch
                        bitDepth = bps
                        duration = Double(totalSamples) / Double(sr)
                    }
                }
            case 4: // VORBIS_COMMENT
                if blockLen <= 2 * 1024 * 1024, let vc = preadBytes(fd: fd, offset: offset, length: blockLen) {
                    parseVorbisComments(
                        vc,
                        title: &title,
                        artist: &artist,
                        albumArtist: &albumArtist,
                        album: &album,
                        year: &year,
                        trackNumber: &trackNumber,
                        discNumber: &discNumber
                    )
                }
            case 6: // PICTURE
                if !hasFrontCover, blockLen <= 16 * 1024 * 1024, let pic = preadBytes(fd: fd, offset: offset, length: blockLen) {
                    if let (picType, data) = parseFLACPicture(pic) {
                        if picType == 3 || artworkData == nil {
                            artworkData = data
                            if picType == 3 { hasFrontCover = true }
                        }
                    }
                }
            default:
                break
            }

            offset += Int64(blockLen)
        }

        guard duration > 0, let sr = sampleRate else { return nil }

        let bitrate = Int(Double(fileSize) * 8.0 / duration / 1000.0)
        let (fallbackArtist, fallbackTitle) = parseFilenameFallback(url: url)
        let finalTitle = title ?? fallbackTitle
        let finalArtist = artist ?? fallbackArtist ?? ""
        let finalAlbumArtist = albumArtist ?? finalArtist

        return ExtractedMetadata(
            title: finalTitle,
            artist: finalArtist,
            albumArtist: finalAlbumArtist,
            album: album ?? "",
            year: year,
            trackNumber: trackNumber,
            discNumber: discNumber,
            duration: duration,
            codec: "flac",
            sampleRate: sr,
            bitDepth: bitDepth,
            bitrate: max(bitrate, 1),
            channels: channels,
            embeddedArtworkData: artworkData
        )
    }

    private func parseVorbisComments(
        _ data: [UInt8],
        title: inout String?,
        artist: inout String?,
        albumArtist: inout String?,
        album: inout String?,
        year: inout Int?,
        trackNumber: inout Int?,
        discNumber: inout Int?
    ) {
        guard data.count >= 8 else { return }
        let vendorLen = Int(readUInt32LE(data, 0))
        var pos = 4 + vendorLen
        guard pos + 4 <= data.count else { return }
        let commentCount = Int(readUInt32LE(data, pos))
        pos += 4

        for _ in 0..<min(commentCount, 256) {
            guard pos + 4 <= data.count else { break }
            let len = Int(readUInt32LE(data, pos))
            pos += 4
            guard len >= 0, pos + len <= data.count else { break }
            let comment = String(decoding: data[pos..<(pos + len)], as: UTF8.self)
            pos += len

            guard let eqIdx = comment.firstIndex(of: "=") else { continue }
            let key = comment[..<eqIdx].uppercased()
            let val = comment[comment.index(after: eqIdx)...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !val.isEmpty else { continue }

            switch key {
            case "TITLE":
                if title == nil { title = val }
            case "ARTIST":
                if artist == nil { artist = val }
            case "ALBUMARTIST", "ALBUM ARTIST":
                if albumArtist == nil { albumArtist = val }
            case "ALBUM":
                if album == nil { album = val }
            case "DATE", "YEAR":
                if year == nil { year = parseLeadingFourDigitYear(val) }
            case "TRACKNUMBER":
                if trackNumber == nil { trackNumber = parseLeadingInt(val) }
            case "DISCNUMBER":
                if discNumber == nil { discNumber = parseLeadingInt(val) }
            default:
                break
            }
        }
    }

    private func parseFLACPicture(_ data: [UInt8]) -> (UInt32, Data)? {
        guard data.count >= 32 else { return nil }
        let picType = readUInt32BE(data, 0)
        let mimeLen = Int(readUInt32BE(data, 4))
        var pos = 8 + mimeLen
        guard pos + 4 <= data.count else { return nil }
        let descLen = Int(readUInt32BE(data, pos))
        pos += 4 + descLen + 16 // width(4)+height(4)+depth(4)+colors(4)
        guard pos + 4 <= data.count else { return nil }
        let imgLen = Int(readUInt32BE(data, pos))
        pos += 4
        guard imgLen >= 16, pos + imgLen <= data.count else { return nil }
        return (picType, Data(data[pos..<(pos + imgLen)]))
    }

    // MARK: - WAV Parser (RIFF fmt/data/LIST-INFO)

    private func parseWAV(url: URL) -> ExtractedMetadata? {
        guard let (fd, fileSize) = openFileDescriptor(url) else { return nil }
        defer { Darwin.close(fd) }

        guard fileSize >= 44,
              let hdr = preadBytes(fd: fd, offset: 0, length: 12),
              hdr.count == 12,
              hdr[0] == 0x52, hdr[1] == 0x49, hdr[2] == 0x46, hdr[3] == 0x46, // "RIFF"
              hdr[8] == 0x57, hdr[9] == 0x41, hdr[10] == 0x56, hdr[11] == 0x45 else { // "WAVE"
            return nil
        }

        var offset: Int64 = 12
        var sampleRate: Int?
        var channels: Int?
        var bitDepth: Int?
        var byteRate: Int = 0
        var dataSize: Int64 = 0

        var title: String?
        var artist: String?
        var album: String?
        var year: Int?
        var trackNumber: Int?

        var chunkCount = 0
        while offset + 8 <= fileSize && chunkCount < 64 {
            chunkCount += 1
            guard let ch = preadBytes(fd: fd, offset: offset, length: 8), ch.count == 8 else { break }
            let chunkId = String(decoding: ch[0..<4], as: UTF8.self)
            let chunkSize = Int64(readUInt32LE(ch, 4))
            offset += 8

            if chunkId == "fmt ", chunkSize >= 16, let fmt = preadBytes(fd: fd, offset: offset, length: 16), fmt.count == 16 {
                channels = Int(readUInt16LE(fmt, 2))
                sampleRate = Int(readUInt32LE(fmt, 4))
                byteRate = Int(readUInt32LE(fmt, 8))
                bitDepth = Int(readUInt16LE(fmt, 14))
            } else if chunkId == "data" {
                dataSize = chunkSize
            } else if chunkId == "LIST", chunkSize >= 4, chunkSize <= 256 * 1024,
                      let listData = preadBytes(fd: fd, offset: offset, length: Int(chunkSize)),
                      listData.count >= 4,
                      listData[0] == 0x49, listData[1] == 0x4E, listData[2] == 0x46, listData[3] == 0x4F { // "INFO"
                var p = 4
                while p + 8 <= listData.count {
                    let subId = String(decoding: listData[p..<(p + 4)], as: UTF8.self)
                    let subLen = Int(readUInt32LE(listData, p + 4))
                    p += 8
                    guard subLen >= 0, p + subLen <= listData.count else { break }
                    if let val = decodeLegacyBytes(listData[p..<(p + subLen)])?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !val.isEmpty {
                        switch subId {
                        case "INAM": title = title ?? val
                        case "IART": artist = artist ?? val
                        case "IPRD": album = album ?? val
                        case "ICRD": year = year ?? parseLeadingFourDigitYear(val)
                        case "ITRK": trackNumber = trackNumber ?? parseLeadingInt(val)
                        default: break
                        }
                    }
                    p += subLen + (subLen & 1)
                }
            }

            offset += chunkSize + (chunkSize & 1)
        }

        guard let sr = sampleRate, sr > 0, dataSize > 0 else { return nil }
        let effectiveByteRate: Int
        if byteRate > 0 {
            effectiveByteRate = byteRate
        } else if let ch = channels, let bd = bitDepth, ch > 0, bd > 0 {
            effectiveByteRate = sr * ch * (bd / 8)
        } else {
            return nil
        }

        let duration = Double(dataSize) / Double(effectiveByteRate)
        guard duration > 0 else { return nil }

        let (fallbackArtist, fallbackTitle) = parseFilenameFallback(url: url)
        let finalTitle = title ?? fallbackTitle
        let finalArtist = artist ?? fallbackArtist ?? ""

        return ExtractedMetadata(
            title: finalTitle,
            artist: finalArtist,
            albumArtist: finalArtist,
            album: album ?? "",
            year: year,
            trackNumber: trackNumber,
            discNumber: nil,
            duration: duration,
            codec: "lpcm",
            sampleRate: sr,
            bitDepth: bitDepth,
            bitrate: effectiveByteRate * 8 / 1000,
            channels: channels,
            embeddedArtworkData: nil
        )
    }

    // MARK: - MP4 / M4A Parser (moov -> mvhd / trak / udta / meta / ilst)

    private func parseMP4(url: URL) -> ExtractedMetadata? {
        guard let (fd, fileSize) = openFileDescriptor(url) else { return nil }
        defer { Darwin.close(fd) }

        guard fileSize >= 16,
              let head = preadBytes(fd: fd, offset: 0, length: 12),
              head.count == 12,
              head[4] == 0x66, head[5] == 0x74, head[6] == 0x79, head[7] == 0x70 else { // "ftyp"
            return nil
        }

        // Locate top-level 'moov' box by hopping box sizes (zero mdat reads!)
        var offset: Int64 = 0
        var moovData: [UInt8]?
        var hops = 0
        while offset + 8 <= fileSize && hops < 64 {
            hops += 1
            guard let hdr = preadBytes(fd: fd, offset: offset, length: 16), hdr.count >= 8 else { break }
            let size32 = UInt64(readUInt32BE(hdr, 0))
            let boxType = String(decoding: hdr[4..<8], as: UTF8.self)
            var boxSize: Int64
            var headerSize: Int64 = 8
            if size32 == 1 && hdr.count >= 16 {
                let hi = UInt64(readUInt32BE(hdr, 8))
                let lo = UInt64(readUInt32BE(hdr, 12))
                boxSize = Int64((hi << 32) | lo)
                headerSize = 16
            } else if size32 == 0 {
                boxSize = fileSize - offset
            } else {
                boxSize = Int64(size32)
            }
            guard boxSize >= headerSize else { break }

            if boxType == "moov" {
                let payloadLen = Int(boxSize - headerSize)
                if payloadLen > 0 && payloadLen <= 24 * 1024 * 1024 {
                    moovData = preadBytes(fd: fd, offset: offset + headerSize, length: payloadLen)
                }
                break
            }
            offset += boxSize
        }

        guard let moov = moovData else { return nil }

        var duration: Double = 0
        var sampleRate: Int?
        var channels: Int?
        var codec: String?
        var title: String?
        var artist: String?
        var albumArtist: String?
        var album: String?
        var year: Int?
        var trackNumber: Int?
        var discNumber: Int?
        var artworkData: Data?

        parseMP4Container(
            moov[...],
            duration: &duration,
            sampleRate: &sampleRate,
            channels: &channels,
            codec: &codec,
            title: &title,
            artist: &artist,
            albumArtist: &albumArtist,
            album: &album,
            year: &year,
            trackNumber: &trackNumber,
            discNumber: &discNumber,
            artworkData: &artworkData
        )

        guard duration > 0 else { return nil }

        let bitrate = Int(Double(fileSize) * 8.0 / duration / 1000.0)
        let (fallbackArtist, fallbackTitle) = parseFilenameFallback(url: url)
        let finalTitle = title ?? fallbackTitle
        let finalArtist = artist ?? fallbackArtist ?? ""
        let finalAlbumArtist = albumArtist ?? finalArtist

        return ExtractedMetadata(
            title: finalTitle,
            artist: finalArtist,
            albumArtist: finalAlbumArtist,
            album: album ?? "",
            year: year,
            trackNumber: trackNumber,
            discNumber: discNumber,
            duration: duration,
            codec: codec ?? "aac",
            sampleRate: sampleRate,
            bitDepth: nil,
            bitrate: max(bitrate, 1),
            channels: channels,
            embeddedArtworkData: artworkData
        )
    }

    private func parseMP4Container(
        _ slice: ArraySlice<UInt8>,
        duration: inout Double,
        sampleRate: inout Int?,
        channels: inout Int?,
        codec: inout String?,
        title: inout String?,
        artist: inout String?,
        albumArtist: inout String?,
        album: inout String?,
        year: inout Int?,
        trackNumber: inout Int?,
        discNumber: inout Int?,
        artworkData: inout Data?
    ) {
        var pos = slice.startIndex
        while pos + 8 <= slice.endIndex {
            let size = Int(readUInt32BE(Array(slice[pos..<(pos + 4)]), 0))
            guard size >= 8, pos + size <= slice.endIndex else { break }
            let boxTypeBytes = slice[(pos + 4)..<(pos + 8)]
            let payload = slice[(pos + 8)..<(pos + size)]
            pos += size

            let b0 = boxTypeBytes[boxTypeBytes.startIndex]
            let b1 = boxTypeBytes[boxTypeBytes.startIndex + 1]
            let b2 = boxTypeBytes[boxTypeBytes.startIndex + 2]
            let b3 = boxTypeBytes[boxTypeBytes.startIndex + 3]

            // mvhd
            if b0 == 0x6D && b1 == 0x76 && b2 == 0x68 && b3 == 0x64 {
                if payload.count >= 20 {
                    let arr = Array(payload)
                    let version = arr[0]
                    if version == 0 && arr.count >= 20 {
                        let timescale = readUInt32BE(arr, 12)
                        let dur = readUInt32BE(arr, 16)
                        if timescale > 0 {
                            duration = Double(dur) / Double(timescale)
                        }
                    } else if version == 1 && arr.count >= 32 {
                        let timescale = readUInt32BE(arr, 20)
                        let durHi = UInt64(readUInt32BE(arr, 24))
                        let durLo = UInt64(readUInt32BE(arr, 28))
                        let dur = (durHi << 32) | durLo
                        if timescale > 0 {
                            duration = Double(dur) / Double(timescale)
                        }
                    }
                }
            }
            // trak, mdia, minf, stbl, udta
            else if (b0 == 0x74 && b1 == 0x72 && b2 == 0x61 && b3 == 0x6B)
                || (b0 == 0x6D && b1 == 0x64 && b2 == 0x69 && b3 == 0x61)
                || (b0 == 0x6D && b1 == 0x69 && b2 == 0x6E && b3 == 0x66)
                || (b0 == 0x73 && b1 == 0x74 && b2 == 0x62 && b3 == 0x6C)
                || (b0 == 0x75 && b1 == 0x64 && b2 == 0x74 && b3 == 0x61) {
                parseMP4Container(
                    payload,
                    duration: &duration,
                    sampleRate: &sampleRate,
                    channels: &channels,
                    codec: &codec,
                    title: &title,
                    artist: &artist,
                    albumArtist: &albumArtist,
                    album: &album,
                    year: &year,
                    trackNumber: &trackNumber,
                    discNumber: &discNumber,
                    artworkData: &artworkData
                )
            }
            // meta (4-byte version/flags header before child boxes)
            else if b0 == 0x6D && b1 == 0x65 && b2 == 0x74 && b3 == 0x61, payload.count > 4 {
                parseMP4Container(
                    payload.dropFirst(4),
                    duration: &duration,
                    sampleRate: &sampleRate,
                    channels: &channels,
                    codec: &codec,
                    title: &title,
                    artist: &artist,
                    albumArtist: &albumArtist,
                    album: &album,
                    year: &year,
                    trackNumber: &trackNumber,
                    discNumber: &discNumber,
                    artworkData: &artworkData
                )
            }
            // stsd (AudioSampleEntry)
            else if b0 == 0x73 && b1 == 0x74 && b2 == 0x73 && b3 == 0x64, payload.count >= 44 {
                let arr = Array(payload)
                let entryType = String(decoding: arr[12..<16], as: UTF8.self)
                if entryType == "mp4a" || entryType == "alac" || entryType == "fLaC" {
                    codec = entryType == "mp4a" ? "aac" : entryType
                    channels = Int(readUInt16BE(arr, 32))
                    let srFixed = readUInt32BE(arr, 40)
                    let sr = Int(srFixed >> 16)
                    if sr > 0 { sampleRate = sr }
                }
            }
            // ilst
            else if b0 == 0x69 && b1 == 0x6C && b2 == 0x73 && b3 == 0x74 {
                parseMP4Ilst(
                    payload,
                    title: &title,
                    artist: &artist,
                    albumArtist: &albumArtist,
                    album: &album,
                    year: &year,
                    trackNumber: &trackNumber,
                    discNumber: &discNumber,
                    artworkData: &artworkData
                )
            }
        }
    }

    private func parseMP4Ilst(
        _ slice: ArraySlice<UInt8>,
        title: inout String?,
        artist: inout String?,
        albumArtist: inout String?,
        album: inout String?,
        year: inout Int?,
        trackNumber: inout Int?,
        discNumber: inout Int?,
        artworkData: inout Data?
    ) {
        var pos = slice.startIndex
        while pos + 8 <= slice.endIndex {
            let size = Int(readUInt32BE(Array(slice[pos..<(pos + 4)]), 0))
            guard size >= 8, pos + size <= slice.endIndex else { break }
            let key = Array(slice[(pos + 4)..<(pos + 8)])
            let itemPayload = slice[(pos + 8)..<(pos + size)]
            pos += size

            // Find inner 'data' atom
            guard let dataBody = findMP4DataAtom(in: itemPayload) else { continue }

            // ©nam (0xA9, 'n', 'a', 'm')
            if key == [0xA9, 0x6E, 0x61, 0x6D] {
                if title == nil { title = decodeMP4UTF8(dataBody) }
            }
            // ©ART
            else if key == [0xA9, 0x41, 0x52, 0x54] {
                if artist == nil { artist = decodeMP4UTF8(dataBody) }
            }
            // aART
            else if key == [0x61, 0x41, 0x52, 0x54] {
                if albumArtist == nil { albumArtist = decodeMP4UTF8(dataBody) }
            }
            // ©alb
            else if key == [0xA9, 0x61, 0x6C, 0x62] {
                if album == nil { album = decodeMP4UTF8(dataBody) }
            }
            // ©day
            else if key == [0xA9, 0x64, 0x61, 0x79] {
                if year == nil, let str = decodeMP4UTF8(dataBody) {
                    year = parseLeadingFourDigitYear(str)
                }
            }
            // trkn
            else if key == [0x74, 0x72, 0x6B, 0x6E], dataBody.count >= 4 {
                let val = Int(readUInt16BE(Array(dataBody), 2))
                if val > 0 { trackNumber = val }
            }
            // disk
            else if key == [0x64, 0x69, 0x73, 0x6B], dataBody.count >= 4 {
                let val = Int(readUInt16BE(Array(dataBody), 2))
                if val > 0 { discNumber = val }
            }
            // covr
            else if key == [0x63, 0x6F, 0x76, 0x72], dataBody.count >= 16 {
                if artworkData == nil { artworkData = Data(dataBody) }
            }
        }
    }

    private func findMP4DataAtom(in slice: ArraySlice<UInt8>) -> ArraySlice<UInt8>? {
        var pos = slice.startIndex
        while pos + 16 <= slice.endIndex {
            let size = Int(readUInt32BE(Array(slice[pos..<(pos + 4)]), 0))
            guard size >= 16, pos + size <= slice.endIndex else { break }
            if slice[pos + 4] == 0x64 && slice[pos + 5] == 0x61 && slice[pos + 6] == 0x74 && slice[pos + 7] == 0x61 {
                // Skip 8-byte box header + 8-byte data type/locale header
                return slice[(pos + 16)..<(pos + size)]
            }
            pos += size
        }
        return nil
    }

    private func decodeMP4UTF8(_ body: ArraySlice<UInt8>) -> String? {
        let str = String(decoding: body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return str.isEmpty ? nil : str
    }
}
