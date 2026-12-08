import Foundation
import GRDB

public enum ScanRootStatus: String, Codable, Sendable, DatabaseValueConvertible {
    case available
    case offline
    case unauthorized
}

public struct ScanRootRecord: Codable, FetchableRecord, MutablePersistableRecord, Sendable, Identifiable, Equatable {
    public static let databaseTableName = "scan_roots"

    public var id: Int64?
    public var path: String
    public var bookmarkData: Data?
    public var status: ScanRootStatus
    public var lastScannedAt: Date?
    public var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case path
        case bookmarkData = "bookmark_data"
        case status
        case lastScannedAt = "last_scanned_at"
        case createdAt = "created_at"
    }

    public init(
        id: Int64? = nil,
        path: String,
        bookmarkData: Data? = nil,
        status: ScanRootStatus = .available,
        lastScannedAt: Date? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.path = path
        self.bookmarkData = bookmarkData
        self.status = status
        self.lastScannedAt = lastScannedAt
        self.createdAt = createdAt
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

public struct TrackRecord: Codable, FetchableRecord, MutablePersistableRecord, Sendable, Identifiable, Equatable {
    public static let databaseTableName = "tracks"

    public var id: Int64?
    public var title: String
    public var artist: String
    public var albumArtist: String
    public var album: String
    public var year: Int?
    public var trackNumber: Int?
    public var discNumber: Int?
    public var duration: Double
    public var artworkHash: String?
    public var searchText: String
    public var sortTitle: String
    public var dateAdded: Date

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case artist
        case albumArtist = "album_artist"
        case album
        case year
        case trackNumber = "track_number"
        case discNumber = "disc_number"
        case duration
        case artworkHash = "artwork_hash"
        case searchText = "search_text"
        case sortTitle = "sort_title"
        case dateAdded = "date_added"
    }

    public init(
        id: Int64? = nil,
        title: String,
        artist: String = "",
        albumArtist: String = "",
        album: String = "",
        year: Int? = nil,
        trackNumber: Int? = nil,
        discNumber: Int? = nil,
        duration: Double = 0,
        artworkHash: String? = nil,
        searchText: String = "",
        sortTitle: String = "",
        dateAdded: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.albumArtist = albumArtist
        self.album = album
        self.year = year
        self.trackNumber = trackNumber
        self.discNumber = discNumber
        self.duration = duration
        self.artworkHash = artworkHash
        self.searchText = searchText
        self.sortTitle = sortTitle
        self.dateAdded = dateAdded
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

public enum AudioFileStatus: String, Codable, Sendable, DatabaseValueConvertible {
    case ok
    case missing
    case unsupported
    case corrupted
}

public struct AudioFileRecord: Codable, FetchableRecord, MutablePersistableRecord, Sendable, Identifiable, Equatable {
    public static let databaseTableName = "audio_files"

    public var id: Int64?
    public var scanRootId: Int64
    public var trackId: Int64?
    public var relativePath: String
    public var fileResourceId: Data?
    public var fileSize: Int64
    public var modifiedAt: Date
    public var fileExtension: String
    public var codec: String?
    public var sampleRate: Int?
    public var bitDepth: Int?
    public var bitrate: Int?
    public var channels: Int?
    public var status: AudioFileStatus
    public var errorMessage: String?

    enum CodingKeys: String, CodingKey {
        case id
        case scanRootId = "scan_root_id"
        case trackId = "track_id"
        case relativePath = "relative_path"
        case fileResourceId = "file_resource_id"
        case fileSize = "file_size"
        case modifiedAt = "modified_at"
        case fileExtension = "extension"
        case codec
        case sampleRate = "sample_rate"
        case bitDepth = "bit_depth"
        case bitrate
        case channels
        case status
        case errorMessage = "error_message"
    }

    public init(
        id: Int64? = nil,
        scanRootId: Int64,
        trackId: Int64? = nil,
        relativePath: String,
        fileResourceId: Data? = nil,
        fileSize: Int64,
        modifiedAt: Date,
        fileExtension: String,
        codec: String? = nil,
        sampleRate: Int? = nil,
        bitDepth: Int? = nil,
        bitrate: Int? = nil,
        channels: Int? = nil,
        status: AudioFileStatus = .ok,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.scanRootId = scanRootId
        self.trackId = trackId
        self.relativePath = relativePath
        self.fileResourceId = fileResourceId
        self.fileSize = fileSize
        self.modifiedAt = modifiedAt
        self.fileExtension = fileExtension
        self.codec = codec
        self.sampleRate = sampleRate
        self.bitDepth = bitDepth
        self.bitrate = bitrate
        self.channels = channels
        self.status = status
        self.errorMessage = errorMessage
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

public enum PlayMode: String, Codable, Sendable, DatabaseValueConvertible {
    case sequential
    case shuffle
    case repeatAll = "repeat_all"
    case repeatOne = "repeat_one"
}

public struct PlaybackStateRecord: Codable, FetchableRecord, PersistableRecord, Sendable, Equatable {
    public static let databaseTableName = "playback_state"

    public var id: Int64
    public var currentTrackId: Int64?
    public var positionSeconds: Double
    public var volume: Double
    public var playMode: PlayMode
    public var queueTrackIdsJson: String
    public var shuffledTrackIdsJson: String?
    public var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case currentTrackId = "current_track_id"
        case positionSeconds = "position_seconds"
        case volume
        case playMode = "play_mode"
        case queueTrackIdsJson = "queue_track_ids_json"
        case shuffledTrackIdsJson = "shuffled_track_ids_json"
        case updatedAt = "updated_at"
    }

    public init(
        id: Int64 = 1,
        currentTrackId: Int64? = nil,
        positionSeconds: Double = 0,
        volume: Double = 1.0,
        playMode: PlayMode = .sequential,
        queueTrackIdsJson: String = "[]",
        shuffledTrackIdsJson: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.currentTrackId = currentTrackId
        self.positionSeconds = positionSeconds
        self.volume = volume
        self.playMode = playMode
        self.queueTrackIdsJson = queueTrackIdsJson
        self.shuffledTrackIdsJson = shuffledTrackIdsJson
        self.updatedAt = updatedAt
    }
}
