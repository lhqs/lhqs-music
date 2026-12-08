import Darwin
import Foundation

public final class TrackLibrarySnapshot: @unchecked Sendable {
    public let revision: UInt64
    public let rows: [TrackRow]
    public let sortTitles: [String]
    public let albumArtists: [String]
    public let discNumbers: [Int]
    public let trackNumbers: [Int]
    public let searchArena: [UInt8]
    public let arenaOffsets: [Int32] // count == rows.count + 1

    public init(
        revision: UInt64,
        rows: [TrackRow],
        sortTitles: [String],
        albumArtists: [String],
        discNumbers: [Int],
        trackNumbers: [Int],
        searchArena: [UInt8],
        arenaOffsets: [Int32]
    ) {
        self.revision = revision
        self.rows = rows
        self.sortTitles = sortTitles
        self.albumArtists = albumArtists
        self.discNumbers = discNumbers
        self.trackNumbers = trackNumbers
        self.searchArena = searchArena
        self.arenaOffsets = arenaOffsets
    }

    public func rows(orderedBy order: TrackSortOrder) -> [TrackRow] {
        if order == .dateAddedDesc {
            return rows
        }
        var indices = Array(0..<rows.count)
        sortIndices(&indices, orderedBy: order)
        return indices.map { rows[$0] }
    }

    public func search(normalizedQuery: String, orderedBy order: TrackSortOrder) -> [TrackRow] {
        guard !normalizedQuery.isEmpty else {
            return rows(orderedBy: order)
        }
        guard !rows.isEmpty, !searchArena.isEmpty else {
            return []
        }

        let needle = Array(normalizedQuery.utf8)
        let needleLen = needle.count
        guard needleLen > 0 else {
            return rows(orderedBy: order)
        }

        var matchedIndices: [Int] = []
        matchedIndices.reserveCapacity(64)

        let totalTracks = rows.count
        searchArena.withUnsafeBufferPointer { haystackBuf in
            guard let basePtr = haystackBuf.baseAddress else { return }
            let totalLen = haystackBuf.count
            needle.withUnsafeBufferPointer { needleBuf in
                guard let needlePtr = needleBuf.baseAddress else { return }

                // Use AVX2-vectorized Darwin.memchr on an anchor byte (last byte of needle,
                // which for UTF-8 CJK is a low-frequency continuation byte) then verify with memcmp.
                let anchorIdx = needleLen - 1
                let anchorByte = Int32(needlePtr[anchorIdx])
                var pos = 0
                var lastTrackIdx = 0

                while pos + needleLen <= totalLen {
                    let searchStart = pos + anchorIdx
                    guard let anchorFound = memchr(basePtr.advanced(by: searchStart), anchorByte, totalLen - searchStart) else {
                        break
                    }
                    let anchorOffset = UnsafePointer(anchorFound.assumingMemoryBound(to: UInt8.self)) - basePtr
                    let candidateOffset = anchorOffset - anchorIdx

                    if needleLen == 1 || memcmp(basePtr.advanced(by: candidateOffset), needlePtr, anchorIdx) == 0 {
                        let hitOffset = Int32(candidateOffset)

                        // Binary search in arenaOffsets[lastTrackIdx..<totalTracks] to find track index
                        var lo = lastTrackIdx
                        var hi = totalTracks - 1
                        while lo < hi {
                            let mid = (lo + hi + 1) >> 1
                            if arenaOffsets[mid] <= hitOffset {
                                lo = mid
                            } else {
                                hi = mid - 1
                            }
                        }

                        // Ensure match does not straddle the 0x00 separator into the next track
                        let trackEnd = arenaOffsets[lo + 1] - 1
                        if Int(hitOffset) + needleLen <= Int(trackEnd) {
                            matchedIndices.append(lo)
                            // Jump directly to the start of the next track
                            lastTrackIdx = lo + 1
                            if lastTrackIdx >= totalTracks {
                                break
                            }
                            pos = Int(arenaOffsets[lastTrackIdx])
                            continue
                        }
                    }

                    pos = candidateOffset + 1
                }
            }
        }

        guard !matchedIndices.isEmpty else { return [] }

        if order != .dateAddedDesc {
            sortIndices(&matchedIndices, orderedBy: order)
        }

        var result: [TrackRow] = []
        result.reserveCapacity(matchedIndices.count)
        for idx in matchedIndices {
            result.append(rows[idx])
        }
        return result
    }

    private func sortIndices(_ indices: inout [Int], orderedBy order: TrackSortOrder) {
        switch order {
        case .dateAddedDesc:
            return
        case .titleAsc:
            indices.sort { a, b in
                let sa = sortTitles[a], sb = sortTitles[b]
                if sa != sb { return sa < sb }
                return rows[a].id < rows[b].id
            }
        case .titleDesc:
            indices.sort { a, b in
                let sa = sortTitles[a], sb = sortTitles[b]
                if sa != sb { return sa > sb }
                return rows[a].id > rows[b].id
            }
        case .artistAsc:
            indices.sort { a, b in
                let ra = rows[a], rb = rows[b]
                if ra.artist != rb.artist { return ra.artist < rb.artist }
                if ra.album != rb.album { return ra.album < rb.album }
                if discNumbers[a] != discNumbers[b] { return discNumbers[a] < discNumbers[b] }
                return trackNumbers[a] < trackNumbers[b]
            }
        case .artistDesc:
            indices.sort { a, b in
                let ra = rows[a], rb = rows[b]
                if ra.artist != rb.artist { return ra.artist > rb.artist }
                return ra.album < rb.album
            }
        case .albumAsc:
            indices.sort { a, b in
                let ra = rows[a], rb = rows[b]
                if ra.album != rb.album { return ra.album < rb.album }
                if discNumbers[a] != discNumbers[b] { return discNumbers[a] < discNumbers[b] }
                return trackNumbers[a] < trackNumbers[b]
            }
        case .albumDesc:
            indices.sort { a, b in
                let ra = rows[a], rb = rows[b]
                if ra.album != rb.album { return ra.album > rb.album }
                if discNumbers[a] != discNumbers[b] { return discNumbers[a] < discNumbers[b] }
                return trackNumbers[a] < trackNumbers[b]
            }
        case .durationAsc:
            indices.sort { a, b in
                let ra = rows[a], rb = rows[b]
                if ra.duration != rb.duration { return ra.duration < rb.duration }
                return sortTitles[a] < sortTitles[b]
            }
        case .durationDesc:
            indices.sort { a, b in
                let ra = rows[a], rb = rows[b]
                if ra.duration != rb.duration { return ra.duration > rb.duration }
                return sortTitles[a] < sortTitles[b]
            }
        }
    }
}
