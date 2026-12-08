import Foundation
import GRDB

public struct AlbumGroup: Codable, FetchableRecord, Sendable, Identifiable, Hashable {
    public let album: String
    public let albumArtist: String
    public let year: Int?
    public let trackCount: Int
    public let totalDuration: Double
    public let artworkHash: String?

    public init(
        album: String,
        albumArtist: String,
        year: Int?,
        trackCount: Int,
        totalDuration: Double,
        artworkHash: String?
    ) {
        self.album = album
        self.albumArtist = albumArtist
        self.year = year
        self.trackCount = trackCount
        self.totalDuration = totalDuration
        self.artworkHash = artworkHash
    }

    public init(row: Row) {
        self.album = row[0] ?? ""
        self.albumArtist = row[1] ?? ""
        self.year = row[2]
        self.trackCount = row[3] ?? 0
        self.totalDuration = row[4] ?? 0
        self.artworkHash = row[5]
    }

    public var id: String { "\(albumArtist)\u{001F}\(album)" }

    public var displayAlbum: String { album.isEmpty ? "未知专辑" : album }
    public var displayArtist: String { albumArtist.isEmpty ? "未知艺术家" : albumArtist }

    enum CodingKeys: String, CodingKey {
        case album
        case albumArtist = "album_artist"
        case year
        case trackCount = "track_count"
        case totalDuration = "total_duration"
        case artworkHash = "artwork_hash"
    }
}

public struct ArtistGroup: Codable, FetchableRecord, Sendable, Identifiable, Hashable {
    public let artist: String
    public let albumCount: Int
    public let trackCount: Int
    public let artworkHash: String?

    public init(
        artist: String,
        albumCount: Int,
        trackCount: Int,
        artworkHash: String?
    ) {
        self.artist = artist
        self.albumCount = albumCount
        self.trackCount = trackCount
        self.artworkHash = artworkHash
    }

    public init(row: Row) {
        self.artist = row[0] ?? ""
        self.albumCount = row[1] ?? 0
        self.trackCount = row[2] ?? 0
        self.artworkHash = row[3]
    }

    public var id: String { artist }
    public var displayArtist: String { artist.isEmpty ? "未知艺术家" : artist }

    enum CodingKeys: String, CodingKey {
        case artist
        case albumCount = "album_count"
        case trackCount = "track_count"
        case artworkHash = "artwork_hash"
    }
}

public struct FolderNode: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public var children: [FolderNode]?
    public var tracks: [TrackRow]

    public init(id: String, name: String, children: [FolderNode]? = nil, tracks: [TrackRow] = []) {
        self.id = id
        self.name = name
        self.children = children
        self.tracks = tracks
    }
}

public enum FolderTreeBuilder {
    public static func build(roots: [ScanRootRecord], tracks: [TrackRow]) -> [FolderNode] {
        var tracksByRootAndDir: [String: [String: [TrackRow]]] = [:]
        tracksByRootAndDir.reserveCapacity(roots.count)

        for track in tracks {
            let dir = parentDirectory(of: track.relativePath)
            tracksByRootAndDir[track.rootPath, default: [:]][dir, default: []].append(track)
        }

        return roots.map { root in
            let dirMap = tracksByRootAndDir[root.path] ?? [:]
            return buildRootNode(rootPath: root.path, dirMap: dirMap)
        }
    }

    private static func buildRootNode(rootPath: String, dirMap: [String: [TrackRow]]) -> FolderNode {
        let rootName = lastPathComponent(of: rootPath)
        let rootTracks = (dirMap[""] ?? []).sorted { $0.title < $1.title }

        // O(D) adjacency list construction instead of O(D^2) repeated full-set filtering
        var visitedDirs = Set<String>()
        visitedDirs.reserveCapacity(dirMap.count * 2)
        var childrenByParent: [String: [String]] = [:]
        childrenByParent.reserveCapacity(dirMap.count)

        for dir in dirMap.keys where !dir.isEmpty {
            var current = dir
            while !current.isEmpty && visitedDirs.insert(current).inserted {
                let parent = parentDirectory(of: current)
                childrenByParent[parent, default: []].append(current)
                current = parent
            }
        }

        func makeSubtree(prefix: String) -> [FolderNode] {
            guard var directChildren = childrenByParent[prefix], !directChildren.isEmpty else {
                return []
            }
            directChildren.sort()

            return directChildren.map { dir in
                let name = lastPathComponent(of: dir)
                let childNodes = makeSubtree(prefix: dir)
                let dirTracks = (dirMap[dir] ?? []).sorted { $0.title < $1.title }
                return FolderNode(
                    id: "\(rootPath)/\(dir)",
                    name: name,
                    children: childNodes.isEmpty ? nil : childNodes,
                    tracks: dirTracks
                )
            }
        }

        let children = makeSubtree(prefix: "")
        return FolderNode(
            id: rootPath,
            name: rootName.isEmpty ? rootPath : rootName,
            children: children.isEmpty ? nil : children,
            tracks: rootTracks
        )
    }

    @inline(__always)
    private static func parentDirectory(of path: String) -> String {
        guard let slashIdx = path.lastIndex(of: "/") else { return "" }
        return String(path[..<slashIdx])
    }

    @inline(__always)
    private static func lastPathComponent(of path: String) -> String {
        let trimmed = path.hasSuffix("/") ? String(path.dropLast()) : path
        guard let slashIdx = trimmed.lastIndex(of: "/") else { return trimmed }
        return String(trimmed[trimmed.index(after: slashIdx)...])
    }
}
