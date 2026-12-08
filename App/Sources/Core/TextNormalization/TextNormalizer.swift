import Foundation

public enum TextNormalizer {
    public static func normalize(_ input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let mutable = NSMutableString(string: trimmed)
        CFStringTransform(mutable, nil, kCFStringTransformFullwidthHalfwidth, false)
        CFStringTransform(mutable, nil, "Hant-Hans" as CFString, false)

        let lowered = (mutable as String).lowercased()
        let components = lowered.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        return components.joined(separator: " ")
    }

    public static func pinyin(_ input: String) -> (full: String, compact: String, initials: String) {
        let normalized = normalize(input)
        guard !normalized.isEmpty else { return ("", "", "") }

        let mutable = NSMutableString(string: normalized)
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripCombiningMarks, false)

        let raw = (mutable as String).lowercased()
        let tokens = raw.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        let full = tokens.joined(separator: " ")
        let compact = tokens.joined()
        let initials = tokens.compactMap { $0.first.map(String.init) }.joined()
        return (full, compact, initials)
    }

    public static func buildSearchText(title: String, artist: String, album: String) -> String {
        var parts: [String] = []
        for field in [title, artist, album] {
            let norm = normalize(field)
            guard !norm.isEmpty else { continue }
            parts.append(norm)
            let py = pinyin(field)
            if !py.full.isEmpty && py.full != norm {
                parts.append(py.full)
            }
            if !py.compact.isEmpty && py.compact != py.full && py.compact != norm {
                parts.append(py.compact)
            }
            if !py.initials.isEmpty && py.initials.count >= 2 && py.initials != py.compact {
                parts.append(py.initials)
            }
        }
        return parts.joined(separator: " ")
    }

    public static func buildSortTitle(_ title: String) -> String {
        let py = pinyin(title)
        if !py.full.isEmpty {
            return py.full
        }
        return normalize(title)
    }
}
