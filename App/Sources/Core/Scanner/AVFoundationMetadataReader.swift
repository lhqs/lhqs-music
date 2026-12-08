import AVFoundation
import Foundation

public enum MetadataReaderError: Error, LocalizedError {
    case unreadableAudio(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableAudio(let detail):
            return detail
        }
    }
}

public struct AVFoundationMetadataReader: MetadataReader {
    public init() {}

    public func readMetadata(from url: URL) async throws -> ExtractedMetadata {
        let asset = AVURLAsset(url: url)

        let durationTime = try await asset.load(.duration)
        let rawSeconds = CMTimeGetSeconds(durationTime)
        let duration = (rawSeconds.isFinite && rawSeconds > 0) ? rawSeconds : 0

        let commonMetadata = try await asset.load(.commonMetadata)
        let allMetadata = try await asset.load(.metadata)
        let tracks = try await asset.load(.tracks)

        let audioTracks = tracks.filter { $0.mediaType == .audio }
        if audioTracks.isEmpty && duration <= 0 {
            throw MetadataReaderError.unreadableAudio("未检测到有效音频轨道")
        }

        let rawTitle = await extractString(from: commonMetadata, key: .commonKeyTitle)
        let rawArtist = await extractString(from: commonMetadata, key: .commonKeyArtist)
        let rawAlbum = await extractString(from: commonMetadata, key: .commonKeyAlbumName)
        let rawAlbumArtist = await extractAlbumArtist(from: allMetadata)

        let (fallbackArtist, fallbackTitle) = parseFilenameFallback(url: url)
        let title = rawTitle ?? fallbackTitle
        let artist = rawArtist ?? fallbackArtist ?? ""
        let albumArtist = rawAlbumArtist ?? artist
        let album = rawAlbum ?? ""

        let year = await extractYear(from: commonMetadata, all: allMetadata)
        let trackNumber = await extractLeadingInt(from: allMetadata, identifiers: [.iTunesMetadataTrackNumber, .id3MetadataTrackNumber])
        let discNumber = await extractLeadingInt(from: allMetadata, identifiers: [.iTunesMetadataDiscNumber, .id3MetadataPartOfASet])
        let embeddedArtwork = await extractArtworkData(common: commonMetadata, all: allMetadata)

        var codec: String?
        var sampleRate: Int?
        var bitDepth: Int?
        var bitrate: Int?
        var channels: Int?

        if let audioTrack = audioTracks.first {
            if let rate = try? await audioTrack.load(.estimatedDataRate), rate > 0 {
                bitrate = Int(rate / 1000)
            }
            if let descriptions = try? await audioTrack.load(.formatDescriptions),
               let firstDesc = descriptions.first {
                let subType = CMFormatDescriptionGetMediaSubType(firstDesc)
                codec = fourCCString(subType)
                if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(firstDesc)?.pointee {
                    if asbd.mSampleRate > 0 { sampleRate = Int(asbd.mSampleRate) }
                    if asbd.mChannelsPerFrame > 0 { channels = Int(asbd.mChannelsPerFrame) }
                    if asbd.mBitsPerChannel > 0 { bitDepth = Int(asbd.mBitsPerChannel) }
                }
            }
        }

        return ExtractedMetadata(
            title: title,
            artist: artist,
            albumArtist: albumArtist,
            album: album,
            year: year,
            trackNumber: trackNumber,
            discNumber: discNumber,
            duration: duration,
            codec: codec,
            sampleRate: sampleRate,
            bitDepth: bitDepth,
            bitrate: bitrate,
            channels: channels,
            embeddedArtworkData: embeddedArtwork
        )
    }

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

    private func extractString(from items: [AVMetadataItem], key: AVMetadataKey) async -> String? {
        for item in items where item.commonKey == key {
            if let str = try? await item.load(.stringValue) {
                let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    private func extractAlbumArtist(from all: [AVMetadataItem]) async -> String? {
        let identifiers: [AVMetadataIdentifier] = [.iTunesMetadataAlbumArtist, .id3MetadataBand]
        for id in identifiers {
            for item in AVMetadataItem.metadataItems(from: all, filteredByIdentifier: id) {
                if let str = try? await item.load(.stringValue) {
                    let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { return trimmed }
                }
            }
        }
        for item in all {
            let keyDesc = (item.key as? String ?? "").lowercased()
            let idDesc = (item.identifier?.rawValue ?? "").lowercased()
            if keyDesc == "albumartist" || keyDesc == "album artist" || keyDesc == "aart" || keyDesc == "tpe2"
                || idDesc.contains("albumartist") || idDesc.contains("tpe2") || idDesc.contains("aart") {
                if let str = try? await item.load(.stringValue) {
                    let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { return trimmed }
                }
            }
        }
        return nil
    }

    private func extractYear(from common: [AVMetadataItem], all: [AVMetadataItem]) async -> Int? {
        if let dateStr = await extractString(from: common, key: .commonKeyCreationDate) {
            if let year = parseLeadingFourDigitYear(dateStr) { return year }
        }
        let yearIds: [AVMetadataIdentifier] = [.id3MetadataYear, .id3MetadataRecordingTime, .iTunesMetadataReleaseDate]
        for id in yearIds {
            for item in AVMetadataItem.metadataItems(from: all, filteredByIdentifier: id) {
                if let str = try? await item.load(.stringValue),
                   let year = parseLeadingFourDigitYear(str) {
                    return year
                }
            }
        }
        return nil
    }

    private func parseLeadingFourDigitYear(_ str: String) -> Int? {
        let digits = str.prefix(4)
        guard digits.count == 4, let year = Int(digits), (1900...2100).contains(year) else {
            return nil
        }
        return year
    }

    private func extractLeadingInt(from all: [AVMetadataItem], identifiers: [AVMetadataIdentifier]) async -> Int? {
        for id in identifiers {
            for item in AVMetadataItem.metadataItems(from: all, filteredByIdentifier: id) {
                if let num = try? await item.load(.numberValue) {
                    let val = num.intValue
                    if val > 0 { return val }
                }
                if let str = try? await item.load(.stringValue) {
                    let firstPart = str.split(separator: "/").first.map(String.init) ?? str
                    if let val = Int(firstPart.trimmingCharacters(in: .whitespaces)), val > 0 {
                        return val
                    }
                }
            }
        }
        return nil
    }

    private func extractArtworkData(common: [AVMetadataItem], all: [AVMetadataItem]) async -> Data? {
        let commonArt = AVMetadataItem.metadataItems(from: common, filteredByIdentifier: .commonIdentifierArtwork)
        for item in commonArt {
            if let data = try? await item.load(.dataValue), !data.isEmpty {
                return data
            }
        }
        for item in all where item.commonKey == .commonKeyArtwork {
            if let data = try? await item.load(.dataValue), !data.isEmpty {
                return data
            }
        }
        return nil
    }

    private func fourCCString(_ code: FourCharCode) -> String? {
        let bytes: [UInt8] = [
            UInt8((code >> 24) & 0xFF),
            UInt8((code >> 16) & 0xFF),
            UInt8((code >> 8) & 0xFF),
            UInt8(code & 0xFF)
        ]
        let str = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return str.isEmpty ? nil : str
    }
}
