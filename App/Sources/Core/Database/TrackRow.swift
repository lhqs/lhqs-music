import Foundation
import GRDB

public struct TrackRow: Codable, FetchableRecord, Sendable, Identifiable, Hashable {
    public let id: Int64
    public let title: String
    public let artist: String
    public let album: String
    public let duration: Double
    public let artworkHash: String?
    public let dateAdded: Date
    public let rootPath: String
    public let relativePath: String
    public let fileExtension: String
    public let sampleRate: Int?

    public init(
        id: Int64,
        title: String,
        artist: String,
        album: String,
        duration: Double,
        artworkHash: String? = nil,
        dateAdded: Date = Date(),
        rootPath: String,
        relativePath: String,
        fileExtension: String,
        sampleRate: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.artworkHash = artworkHash
        self.dateAdded = dateAdded
        self.rootPath = rootPath
        self.relativePath = relativePath
        self.fileExtension = fileExtension
        self.sampleRate = sampleRate
    }

    public var fullPath: String {
        if rootPath.hasSuffix("/") {
            return rootPath + relativePath
        }
        return rootPath + "/" + relativePath
    }

    public var formattedDuration: String {
        let totalSeconds = max(0, Int(duration.rounded()))
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case artist
        case album
        case duration
        case artworkHash = "artwork_hash"
        case dateAdded = "date_added"
        case rootPath = "root_path"
        case relativePath = "relative_path"
        case fileExtension = "extension"
        case sampleRate = "sample_rate"
    }
}

public struct AudioFileIssueRow: Codable, FetchableRecord, Sendable, Identifiable, Hashable {
    public let id: Int64
    public let scanRootId: Int64
    public let rootPath: String
    public let relativePath: String
    public let fileExtension: String
    public let fileSize: Int64
    public let status: AudioFileStatus
    public let errorMessage: String?

    public var fullPath: String {
        if rootPath.hasSuffix("/") {
            return rootPath + relativePath
        }
        return rootPath + "/" + relativePath
    }

    public var fileName: String {
        URL(fileURLWithPath: relativePath).lastPathComponent
    }

    enum CodingKeys: String, CodingKey {
        case id
        case scanRootId = "scan_root_id"
        case rootPath = "root_path"
        case relativePath = "relative_path"
        case fileExtension = "extension"
        case fileSize = "file_size"
        case status
        case errorMessage = "error_message"
    }
}

public struct AudioFileSourceRow: Codable, FetchableRecord, Sendable, Identifiable, Hashable {
    public let id: Int64
    public let rootPath: String
    public let relativePath: String
    public let fileExtension: String
    public let codec: String?
    public let sampleRate: Int?
    public let bitDepth: Int?
    public let bitrate: Int?
    public let channels: Int?
    public let fileSize: Int64
    public let status: AudioFileStatus

    public var fullPath: String {
        if rootPath.hasSuffix("/") {
            return rootPath + relativePath
        }
        return rootPath + "/" + relativePath
    }

    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    enum CodingKeys: String, CodingKey {
        case id
        case rootPath = "root_path"
        case relativePath = "relative_path"
        case fileExtension = "extension"
        case codec
        case sampleRate = "sample_rate"
        case bitDepth = "bit_depth"
        case bitrate
        case channels
        case fileSize = "file_size"
        case status
    }
}
