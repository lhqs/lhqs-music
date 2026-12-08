import AVFoundation
import Foundation
import os

public enum ReplayGainParser {
    public static func parseDecibels(_ raw: String) -> Double? {
        let cleaned = raw
            .lowercased()
            .replacingOccurrences(of: "db", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }

    public static func linearMultiplier(fromDecibels db: Double, clampRange: ClosedRange<Double> = -18.0...6.0) -> Float {
        let clamped = min(max(db, clampRange.lowerBound), clampRange.upperBound)
        let linear = pow(10.0, clamped / 20.0)
        return Float(min(max(linear, 0.05), 2.0))
    }
}

public enum ReplayGainLoader {
    private static let cache = OSAllocatedUnfairLock(initialState: [String: Double?]())
    private static let maxCacheEntries = 2048

    public static func loadGainDecibels(for url: URL) async -> Double? {
        let key = url.path
        if let cached = cache.withLock({ $0[key] }) {
            return cached
        }

        // Fast native probe for MP3 (ID3v2 TXXX) / FLAC (Vorbis comment) before touching AVURLAsset
        let ext = url.pathExtension.lowercased()
        let result: Double?
        if ext == "mp3" || ext == "flac" {
            result = readNativeReplayGain(url: url, ext: ext)
        } else {
            result = await readAVFoundationReplayGain(url: url)
        }

        cache.withLock { dict in
            if dict.count >= maxCacheEntries {
                dict.removeAll(keepingCapacity: true)
            }
            dict[key] = result
        }
        return result
    }

    private static func readAVFoundationReplayGain(url: URL) async -> Double? {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: false])
        guard let items = try? await asset.load(.metadata) else { return nil }

        var albumGain: Double?
        for item in items {
            let keyDesc = (item.key as? String ?? "").lowercased()
            let idDesc = (item.identifier?.rawValue ?? "").lowercased()
            let combined = "\(keyDesc) \(idDesc)"

            if combined.contains("replaygain_track_gain") {
                if let str = try? await item.load(.stringValue),
                   let db = ReplayGainParser.parseDecibels(str) {
                    return db
                }
            } else if albumGain == nil && combined.contains("replaygain_album_gain") {
                if let str = try? await item.load(.stringValue),
                   let db = ReplayGainParser.parseDecibels(str) {
                    albumGain = db
                }
            }
        }
        return albumGain
    }

    private static func readNativeReplayGain(url: URL, ext: String) -> Double? {
        let fd = url.path.withCString { Darwin.open($0, O_RDONLY) }
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }

        // Read first 64 KB — sufficient to cover ID3v2 TXXX or FLAC VORBIS_COMMENT tags
        var buf = [UInt8](repeating: 0, count: 65_536)
        let bytesRead = buf.withUnsafeMutableBytes { raw -> Int in
            guard let base = raw.baseAddress else { return -1 }
            return Darwin.pread(fd, base, 65_536, 0)
        }
        guard bytesRead > 32 else { return nil }
        let slice = buf[0..<bytesRead]

        // Case-insensitive search for "replaygain_track_gain" then "replaygain_album_gain"
        if let val = extractReplayGainValue(in: slice, key: "replaygain_track_gain") {
            return val
        }
        if let val = extractReplayGainValue(in: slice, key: "replaygain_album_gain") {
            return val
        }
        return nil
    }

    private static func extractReplayGainValue(in bytes: ArraySlice<UInt8>, key: String) -> Double? {
        let keyBytes = Array(key.utf8)
        let kLen = keyBytes.count
        guard bytes.count > kLen + 2 else { return nil }

        let limit = bytes.endIndex - kLen - 2
        var i = bytes.startIndex
        while i <= limit {
            var matched = true
            for j in 0..<kLen {
                let b = bytes[i + j]
                let lower = (b >= 65 && b <= 90) ? (b + 32) : b
                if lower != keyBytes[j] {
                    matched = false
                    break
                }
            }
            if matched {
                var valStart = i + kLen
                // Skip separator ('=' in FLAC or 0x00 in ID3v2 TXXX)
                while valStart < bytes.endIndex && (bytes[valStart] == 0x3D || bytes[valStart] == 0x00 || bytes[valStart] == 0x20) {
                    valStart += 1
                }
                var valEnd = valStart
                let maxEnd = min(bytes.endIndex, valStart + 24)
                while valEnd < maxEnd {
                    let c = bytes[valEnd]
                    if c == 0x00 || c == 0x0A || c == 0x0D { break }
                    valEnd += 1
                }
                if valEnd > valStart {
                    let raw = String(decoding: bytes[valStart..<valEnd], as: UTF8.self)
                    if let db = ReplayGainParser.parseDecibels(raw) {
                        return db
                    }
                }
            }
            i += 1
        }
        return nil
    }
}
