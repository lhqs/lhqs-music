import AVFoundation
import Foundation

public struct LyricLine: Identifiable, Equatable, Sendable {
    public let id: Int
    public let time: Double?
    public let text: String

    public init(id: Int, time: Double?, text: String) {
        self.id = id
        self.time = time
        self.text = text
    }
}

public struct ParsedLyrics: Equatable, Sendable {
    public let lines: [LyricLine]
    public let isSynced: Bool

    public init(lines: [LyricLine], isSynced: Bool) {
        self.lines = lines
        self.isSynced = isSynced
    }

    public func activeLineIndex(at currentTime: Double) -> Int? {
        guard isSynced, !lines.isEmpty else { return nil }
        var active: Int?
        for (idx, line) in lines.enumerated() {
            if let t = line.time, t <= currentTime + 0.15 {
                active = idx
            } else if let t = line.time, t > currentTime + 0.15 {
                break
            }
        }
        return active
    }
}

public enum LrcParser {
    private static let timestampRegex = try! NSRegularExpression(
        pattern: #"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]"#
    )
    private static let offsetRegex = try! NSRegularExpression(
        pattern: #"^\[offset:([+-]?\d+)\]$"#,
        options: .caseInsensitive
    )

    public static func parse(_ raw: String) -> ParsedLyrics {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var offsetSeconds: Double = 0
        var syncedEntries: [(time: Double, text: String)] = []
        var plainLines: [String] = []

        for rawLine in normalized.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }

            let nsLine = line as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)

            if let offsetMatch = offsetRegex.firstMatch(in: line, range: fullRange),
               offsetMatch.numberOfRanges >= 2 {
                let msStr = nsLine.substring(with: offsetMatch.range(at: 1))
                if let ms = Double(msStr) {
                    offsetSeconds = ms / 1000.0
                }
                continue
            }

            let matches = timestampRegex.matches(in: line, range: fullRange)
            if matches.isEmpty {
                // Skip pure metadata tags like [ti:...], [ar:...], [al:...], [by:...]
                if line.hasPrefix("[") && line.hasSuffix("]") && line.contains(":") {
                    continue
                }
                plainLines.append(line)
                continue
            }

            let lastEnd = matches.last.map { $0.range.location + $0.range.length } ?? 0
            let lyricText = nsLine.substring(from: lastEnd).trimmingCharacters(in: .whitespaces)
            guard !lyricText.isEmpty else { continue }

            for match in matches {
                let minStr = nsLine.substring(with: match.range(at: 1))
                let secStr = nsLine.substring(with: match.range(at: 2))
                let fracRange = match.range(at: 3)
                var fracSeconds = 0.0
                if fracRange.location != NSNotFound {
                    let fracStr = nsLine.substring(with: fracRange)
                    if let val = Double(fracStr) {
                        switch fracStr.count {
                        case 1: fracSeconds = val / 10.0
                        case 2: fracSeconds = val / 100.0
                        default: fracSeconds = val / 1000.0
                        }
                    }
                }
                if let m = Double(minStr), let s = Double(secStr) {
                    let total = max(0, m * 60.0 + s + fracSeconds - offsetSeconds)
                    syncedEntries.append((total, lyricText))
                }
            }
        }

        if !syncedEntries.isEmpty {
            syncedEntries.sort { $0.time < $1.time }
            let lines = syncedEntries.enumerated().map { idx, item in
                LyricLine(id: idx, time: item.time, text: item.text)
            }
            return ParsedLyrics(lines: lines, isSynced: true)
        }

        let lines = plainLines.enumerated().map { idx, text in
            LyricLine(id: idx, time: nil, text: text)
        }
        return ParsedLyrics(lines: lines, isSynced: false)
    }
}

public enum LyricsLoader {
    public static func loadLyrics(for trackURL: URL) async -> ParsedLyrics? {
        let lrcURL = trackURL.deletingPathExtension().appendingPathExtension("lrc")
        if FileManager.default.fileExists(atPath: lrcURL.path),
           let content = readTextFile(at: lrcURL) {
            let parsed = LrcParser.parse(content)
            if !parsed.lines.isEmpty {
                return parsed
            }
        }

        // Fallback: embedded lyrics in audio metadata
        let asset = AVURLAsset(url: trackURL)
        if let rawLyrics = try? await asset.load(.lyrics),
           !rawLyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let parsed = LrcParser.parse(rawLyrics)
            if !parsed.lines.isEmpty {
                return parsed
            }
        }
        return nil
    }

    private static func readTextFile(at url: URL) -> String? {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        let gbkEncoding = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        )
        return String(data: data, encoding: gbkEncoding)
    }
}
