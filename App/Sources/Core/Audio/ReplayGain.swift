import AVFoundation
import Foundation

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
    public static func loadGainDecibels(for url: URL) async -> Double? {
        let asset = AVURLAsset(url: url)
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
}
