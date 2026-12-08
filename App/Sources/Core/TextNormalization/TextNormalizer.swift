import Foundation
import os

public enum TextNormalizer {
    private struct CacheStorage {
        var normalizeCache: [String: String] = [:]
        var pinyinCache: [String: String] = [:]
    }

    private static let cache = OSAllocatedUnfairLock(initialState: CacheStorage())
    private static let maxCacheEntries = 16_384

    public static func normalize(_ input: String) -> String {
        guard !input.isEmpty else { return "" }

        if isPureASCII(input) {
            return normalizeASCII(input)
        }

        // Fast path: check whole-string cache for common repeated artist/album/query strings
        if let cached = cache.withLock({ $0.normalizeCache[input] }) {
            return cached
        }

        let transformed = normalizeNonASCIIByRuns(input)

        cache.withLock { state in
            if state.normalizeCache.count >= maxCacheEntries {
                state.normalizeCache.removeAll(keepingCapacity: true)
            }
            state.normalizeCache[input] = transformed
        }
        return transformed
    }

    public static func pinyin(_ input: String) -> (full: String, compact: String, initials: String) {
        let normalized = normalize(input)
        return pinyinFromNormalized(normalized)
    }

    public static func buildSearchText(title: String, artist: String, album: String) -> String {
        buildSearchAndSort(title: title, artist: artist, album: album).searchText
    }

    public static func buildSortTitle(_ title: String) -> String {
        let norm = normalize(title)
        guard !norm.isEmpty else { return "" }
        if isPureASCII(norm) {
            return norm
        }
        let py = pinyinFromNormalized(norm)
        return py.full.isEmpty ? norm : py.full
    }

    public static func buildSearchAndSort(
        title: String,
        artist: String,
        album: String
    ) -> (searchText: String, sortTitle: String) {
        var parts: [String] = []
        parts.reserveCapacity(12)

        var resolvedSortTitle = ""

        let fields = [title, artist, album]
        for (idx, field) in fields.enumerated() {
            let norm = normalize(field)
            guard !norm.isEmpty else { continue }
            parts.append(norm)

            if isPureASCII(norm) {
                if idx == 0 {
                    resolvedSortTitle = norm
                }
                let py = asciiTokenForms(norm)
                if !py.full.isEmpty && py.full != norm {
                    parts.append(py.full)
                }
                if !py.compact.isEmpty && py.compact != py.full && py.compact != norm {
                    parts.append(py.compact)
                }
                if py.initials.count >= 2 && py.initials != py.compact {
                    parts.append(py.initials)
                }
            } else {
                let py = pinyinFromNormalized(norm)
                if idx == 0 {
                    resolvedSortTitle = py.full.isEmpty ? norm : py.full
                }
                if !py.full.isEmpty && py.full != norm {
                    parts.append(py.full)
                }
                if !py.compact.isEmpty && py.compact != py.full && py.compact != norm {
                    parts.append(py.compact)
                }
                if py.initials.count >= 2 && py.initials != py.compact {
                    parts.append(py.initials)
                }
            }
        }

        return (parts.joined(separator: " "), resolvedSortTitle)
    }

    // MARK: - Internal Fast Paths

    @inline(__always)
    private static func isPureASCII(_ s: String) -> Bool {
        for byte in s.utf8 where byte >= 0x80 {
            return false
        }
        return true
    }

    private static func normalizeASCII(_ input: String) -> String {
        var out: [UInt8] = []
        out.reserveCapacity(input.utf8.count)
        var inSpace = true
        for b in input.utf8 {
            if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0B || b == 0x0C {
                if !inSpace {
                    out.append(0x20)
                    inSpace = true
                }
            } else {
                let lower = (b >= 65 && b <= 90) ? (b + 32) : b
                out.append(lower)
                inSpace = false
            }
        }
        if out.last == 0x20 {
            out.removeLast()
        }
        return String(decoding: out, as: UTF8.self)
    }

    private static func normalizeNonASCIIByRuns(_ input: String) -> String {
        // Transform contiguous non-ASCII runs with per-run memoization so phrases like
        // "歌曲标题 1234" only run CFStringTransform once on "歌曲标题" while preserving
        // fullword Hant-Hans & FullwidthHalfwidth accuracy.
        var result = String()
        result.reserveCapacity(input.utf8.count)

        var idx = input.startIndex
        var pendingSpace = false
        var hasWritten = false

        while idx < input.endIndex {
            let scalar = input.unicodeScalars[idx]
            if scalar.value < 0x80 {
                let b = UInt8(scalar.value)
                if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0B || b == 0x0C {
                    if hasWritten { pendingSpace = true }
                } else {
                    if pendingSpace {
                        result.append(" ")
                        pendingSpace = false
                    }
                    let lower = (b >= 65 && b <= 90) ? (b + 32) : b
                    result.append(Character(UnicodeScalar(lower)))
                    hasWritten = true
                }
                idx = input.unicodeScalars.index(after: idx)
            } else {
                let runStart = idx
                while idx < input.endIndex && input.unicodeScalars[idx].value >= 0x80 {
                    idx = input.unicodeScalars.index(after: idx)
                }
                let run = String(input[runStart..<idx])
                let normRun = normalizeNonASCIIRunCached(run)
                if !normRun.isEmpty {
                    if pendingSpace {
                        result.append(" ")
                        pendingSpace = false
                    }
                    result.append(normRun)
                    hasWritten = true
                }
            }
        }
        return result
    }

    private static func normalizeNonASCIIRunCached(_ run: String) -> String {
        if let cached = cache.withLock({ $0.normalizeCache[run] }) {
            return cached
        }

        let mutable = NSMutableString(string: run)
        CFStringTransform(mutable, nil, kCFStringTransformFullwidthHalfwidth, false)
        CFStringTransform(mutable, nil, "Hant-Hans" as CFString, false)

        let lowered = (mutable as String).lowercased()
        let cleaned = collapseWhitespace(lowered)

        cache.withLock { state in
            if state.normalizeCache.count >= maxCacheEntries {
                state.normalizeCache.removeAll(keepingCapacity: true)
            }
            state.normalizeCache[run] = cleaned
        }
        return cleaned
    }

    private static func pinyinFromNormalized(_ normalized: String) -> (full: String, compact: String, initials: String) {
        guard !normalized.isEmpty else { return ("", "", "") }

        if isPureASCII(normalized) {
            return asciiTokenForms(normalized)
        }

        // Convert only non-ASCII runs via cached Latin transform, preserving word-level polyphones
        var latin = String()
        latin.reserveCapacity(normalized.utf8.count * 2)

        var idx = normalized.startIndex
        while idx < normalized.endIndex {
            let scalar = normalized.unicodeScalars[idx]
            if scalar.value < 0x80 {
                let runStart = idx
                while idx < normalized.endIndex && normalized.unicodeScalars[idx].value < 0x80 {
                    idx = normalized.unicodeScalars.index(after: idx)
                }
                latin.append(contentsOf: normalized[runStart..<idx])
            } else {
                let runStart = idx
                while idx < normalized.endIndex && normalized.unicodeScalars[idx].value >= 0x80 {
                    idx = normalized.unicodeScalars.index(after: idx)
                }
                let run = String(normalized[runStart..<idx])
                let latinRun = toLatinRunCached(run)
                if !latin.isEmpty && !latin.hasSuffix(" ") {
                    latin.append(" ")
                }
                latin.append(latinRun)
                latin.append(" ")
            }
        }

        return asciiTokenForms(latin)
    }

    private static func toLatinRunCached(_ run: String) -> String {
        if let cached = cache.withLock({ $0.pinyinCache[run] }) {
            return cached
        }

        let mutable = NSMutableString(string: run)
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripCombiningMarks, false)
        let raw = (mutable as String).lowercased()

        cache.withLock { state in
            if state.pinyinCache.count >= maxCacheEntries {
                state.pinyinCache.removeAll(keepingCapacity: true)
            }
            state.pinyinCache[run] = raw
        }
        return raw
    }

    private static func asciiTokenForms(_ input: String) -> (full: String, compact: String, initials: String) {
        var fullBytes: [UInt8] = []
        var compactBytes: [UInt8] = []
        var initialBytes: [UInt8] = []
        let n = input.utf8.count
        fullBytes.reserveCapacity(n)
        compactBytes.reserveCapacity(n)
        initialBytes.reserveCapacity(16)

        var inToken = false
        for b in input.utf8 {
            let isLower = (b >= 97 && b <= 122)
            let isUpper = (b >= 65 && b <= 90)
            let isDigit = (b >= 48 && b <= 57)
            if isLower || isUpper || isDigit {
                let lower = isUpper ? (b + 32) : b
                if !inToken {
                    if !fullBytes.isEmpty {
                        fullBytes.append(0x20)
                    }
                    initialBytes.append(lower)
                    inToken = true
                }
                fullBytes.append(lower)
                compactBytes.append(lower)
            } else {
                inToken = false
            }
        }

        return (
            String(decoding: fullBytes, as: UTF8.self),
            String(decoding: compactBytes, as: UTF8.self),
            String(decoding: initialBytes, as: UTF8.self)
        )
    }

    private static func collapseWhitespace(_ input: String) -> String {
        let components = input.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        return components.joined(separator: " ")
    }
}
