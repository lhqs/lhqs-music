import Foundation

public enum M3UPlaylistIO {
    public static func export(tracks: [TrackRow]) -> String {
        var lines = ["#EXTM3U"]
        for track in tracks {
            let durationSec = max(0, Int(track.duration.rounded()))
            let displayArtist = track.artist.isEmpty ? "Unknown" : track.artist
            lines.append("#EXTINF:\(durationSec),\(displayArtist) - \(track.title)")
            lines.append(track.fullPath)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func parsePaths(from content: String, baseDirectory: URL? = nil) -> [String] {
        let normalized = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var paths: [String] = []
        for rawLine in normalized.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }

            if line.hasPrefix("file://"), let url = URL(string: line) {
                paths.append(url.standardizedFileURL.path)
            } else if (line as NSString).isAbsolutePath {
                paths.append(URL(fileURLWithPath: line).standardizedFileURL.path)
            } else if let baseDirectory {
                paths.append(baseDirectory.appendingPathComponent(line).standardizedFileURL.path)
            } else {
                paths.append(line)
            }
        }
        return paths
    }
}
