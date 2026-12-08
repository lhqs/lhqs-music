import Foundation

public struct CueTrack: Equatable, Hashable, Identifiable, Sendable {
    public let trackNumber: Int
    public let title: String
    public let performer: String
    public let fileName: String
    public let startTimeSeconds: Double

    public var id: Int { trackNumber }
}

public struct CueSheet: Equatable, Hashable, Sendable {
    public let albumTitle: String
    public let albumPerformer: String
    public let tracks: [CueTrack]
}

public enum CueSheetParser {
    public static func parse(_ content: String) -> CueSheet? {
        let normalized = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var albumTitle = ""
        var albumPerformer = ""
        var currentFile = ""

        var currentTrackNumber: Int?
        var currentTrackTitle = ""
        var currentTrackPerformer = ""
        var currentStartTime: Double?

        var tracks: [CueTrack] = []

        func flushTrack() {
            guard let num = currentTrackNumber, let start = currentStartTime else { return }
            tracks.append(CueTrack(
                trackNumber: num,
                title: currentTrackTitle.isEmpty ? "Track \(num)" : currentTrackTitle,
                performer: currentTrackPerformer.isEmpty ? albumPerformer : currentTrackPerformer,
                fileName: currentFile,
                startTimeSeconds: start
            ))
            currentTrackNumber = nil
            currentTrackTitle = ""
            currentTrackPerformer = ""
            currentStartTime = nil
        }

        for rawLine in normalized.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            if line.uppercased().hasPrefix("FILE ") {
                flushTrack()
                currentFile = extractQuotedValue(from: line) ?? ""
            } else if line.uppercased().hasPrefix("TRACK ") {
                flushTrack()
                let parts = line.split(separator: " ")
                if parts.count >= 2, let num = Int(parts[1]) {
                    currentTrackNumber = num
                }
            } else if line.uppercased().hasPrefix("TITLE ") {
                let val = extractQuotedValue(from: line) ?? ""
                if currentTrackNumber == nil {
                    albumTitle = val
                } else {
                    currentTrackTitle = val
                }
            } else if line.uppercased().hasPrefix("PERFORMER ") {
                let val = extractQuotedValue(from: line) ?? ""
                if currentTrackNumber == nil {
                    albumPerformer = val
                } else {
                    currentTrackPerformer = val
                }
            } else if line.uppercased().hasPrefix("INDEX 01 ") {
                let timeToken = line.dropFirst("INDEX 01 ".count).trimmingCharacters(in: .whitespaces)
                currentStartTime = parseCueTimestamp(timeToken)
            }
        }

        flushTrack()
        guard !tracks.isEmpty else { return nil }
        return CueSheet(albumTitle: albumTitle, albumPerformer: albumPerformer, tracks: tracks)
    }

    private static func extractQuotedValue(from line: String) -> String? {
        guard let firstQuote = line.firstIndex(of: "\""),
              let secondQuote = line[line.index(after: firstQuote)...].firstIndex(of: "\"") else {
            return nil
        }
        return String(line[line.index(after: firstQuote)..<secondQuote])
    }

    private static func parseCueTimestamp(_ token: String) -> Double? {
        let parts = token.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let minutes = Double(parts[0])
        let seconds = Double(parts[1])
        let frames = Double(parts[2])
        return minutes * 60.0 + seconds + frames / 75.0
    }
}
