import Foundation

public struct ExtractedMetadata: Sendable {
    public let title: String
    public let artist: String
    public let albumArtist: String
    public let album: String
    public let year: Int?
    public let trackNumber: Int?
    public let discNumber: Int?
    public let duration: Double
    public let codec: String?
    public let sampleRate: Int?
    public let bitDepth: Int?
    public let bitrate: Int?
    public let channels: Int?
    public let embeddedArtworkData: Data?

    public init(
        title: String,
        artist: String = "",
        albumArtist: String = "",
        album: String = "",
        year: Int? = nil,
        trackNumber: Int? = nil,
        discNumber: Int? = nil,
        duration: Double = 0,
        codec: String? = nil,
        sampleRate: Int? = nil,
        bitDepth: Int? = nil,
        bitrate: Int? = nil,
        channels: Int? = nil,
        embeddedArtworkData: Data? = nil
    ) {
        self.title = title
        self.artist = artist
        self.albumArtist = albumArtist
        self.album = album
        self.year = year
        self.trackNumber = trackNumber
        self.discNumber = discNumber
        self.duration = duration
        self.codec = codec
        self.sampleRate = sampleRate
        self.bitDepth = bitDepth
        self.bitrate = bitrate
        self.channels = channels
        self.embeddedArtworkData = embeddedArtworkData
    }
}

public protocol MetadataReader: Sendable {
    func readMetadata(from url: URL) async throws -> ExtractedMetadata
}
