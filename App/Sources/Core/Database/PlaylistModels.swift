import Foundation
import GRDB

public struct PlaylistRecord: Codable, FetchableRecord, MutablePersistableRecord, Sendable, Identifiable, Equatable, Hashable {
    public static let databaseTableName = "playlists"

    public var id: Int64?
    public var name: String
    public var createdAt: Date
    public var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    public init(
        id: Int64? = nil,
        name: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

public struct PlaylistSummary: Codable, FetchableRecord, Sendable, Identifiable, Hashable {
    public let id: Int64
    public let name: String
    public let trackCount: Int
    public let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case trackCount = "track_count"
        case updatedAt = "updated_at"
    }
}

public struct PlaylistItemRecord: Codable, FetchableRecord, MutablePersistableRecord, Sendable, Identifiable, Equatable {
    public static let databaseTableName = "playlist_items"

    public var id: Int64?
    public var playlistId: Int64
    public var trackId: Int64
    public var position: Int
    public var addedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case playlistId = "playlist_id"
        case trackId = "track_id"
        case position
        case addedAt = "added_at"
    }

    public init(
        id: Int64? = nil,
        playlistId: Int64,
        trackId: Int64,
        position: Int,
        addedAt: Date = Date()
    ) {
        self.id = id
        self.playlistId = playlistId
        self.trackId = trackId
        self.position = position
        self.addedAt = addedAt
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

public struct PlaylistTrackEntry: Identifiable, Hashable, Sendable {
    public let itemId: Int64
    public let position: Int
    public let track: TrackRow

    public var id: Int64 { itemId }
}

public struct PlayHistoryRecord: Codable, FetchableRecord, MutablePersistableRecord, Sendable, Identifiable, Equatable {
    public static let databaseTableName = "play_history"

    public var id: Int64?
    public var trackId: Int64
    public var playedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case trackId = "track_id"
        case playedAt = "played_at"
    }

    public init(id: Int64? = nil, trackId: Int64, playedAt: Date = Date()) {
        self.id = id
        self.trackId = trackId
        self.playedAt = playedAt
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

public struct PlayHistoryEntry: Identifiable, Hashable, Sendable {
    public let historyId: Int64
    public let playedAt: Date
    public let track: TrackRow

    public var id: Int64 { historyId }
}
