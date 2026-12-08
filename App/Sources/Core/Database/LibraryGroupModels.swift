import Foundation
import GRDB

public struct AlbumGroup: Codable, FetchableRecord, Sendable, Identifiable, Hashable {
    public let album: String
    public let albumArtist: String
    public let year: Int?
    public let trackCount: Int
    public let totalDuration: Double
    public let artworkHash: String?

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
        for track in tracks {
            let dir = (track.relativePath as NSString).deletingLastPathComponent
            tracksByRootAndDir[track.rootPath, default: [:]][dir, default: []].append(track)
        }

        return roots.map { root in
            let dirMap = tracksByRootAndDir[root.path] ?? [:]
            return buildRootNode(rootPath: root.path, dirMap: dirMap)
        }
    }

    private static func buildRootNode(rootPath: String, dirMap: [String: [TrackRow]]) -> FolderNode {
        let rootName = URL(fileURLWithPath: rootPath).lastPathComponent
        let rootTracks = (dirMap[""] ?? []).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }

        var subDirs = Set(dirMap.keys.filter { !$0.isEmpty })
        // Include intermediate directories
        for dir in Array(subDirs) {
            var current = (dir as NSString).deletingLastPathComponent
            while !current.isEmpty {
                subDirs.insert(current)
                current = (current as NSString).deletingLastPathComponent
            }
        }

        func makeSubtree(prefix: String) -> [FolderNode] {
            let directChildren = subDirs.filter { dir in
                let parent = (dir as NSString).deletingLastPathComponent
                return parent == prefix
            }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }

            return directChildren.map { dir in
                let name = (dir as NSString).lastPathComponent
                let childNodes = makeSubtree(prefix: dir)
                let dirTracks = (dirMap[dir] ?? []).sorted {
                    $0.title.localizedStandardCompare($1.title) == .orderedAscending
                }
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
}
