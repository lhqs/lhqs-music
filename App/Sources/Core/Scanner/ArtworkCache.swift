import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

public actor ArtworkCache {
    public let cacheDirectory: URL
    public let maxPixelSize: Int

    private static let sidecarFilenames = [
        "cover.jpg", "cover.jpeg", "cover.png",
        "folder.jpg", "folder.jpeg", "folder.png",
        "album.jpg", "album.jpeg", "album.png"
    ]

    public init(cacheDirectory: URL, maxPixelSize: Int = 320) throws {
        self.cacheDirectory = cacheDirectory
        self.maxPixelSize = maxPixelSize
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    public static func makeDefault() throws -> ArtworkCache {
        try ArtworkCache(cacheDirectory: AppPaths.artworkCacheDirectory())
    }

    public nonisolated func thumbnailURL(for hash: String) -> URL {
        cacheDirectory.appendingPathComponent("\(hash).jpg", isDirectory: false)
    }

    public func storeArtwork(embeddedData: Data?, trackURL: URL) -> String? {
        let imageData: Data
        if let embeddedData, !embeddedData.isEmpty {
            imageData = embeddedData
        } else if let sidecarData = loadSidecarArtwork(near: trackURL) {
            imageData = sidecarData
        } else {
            return nil
        }

        let hash = sha256Prefix(imageData)
        let destURL = thumbnailURL(for: hash)

        if FileManager.default.fileExists(atPath: destURL.path) {
            return hash
        }

        guard let thumbnailData = makeJPEGThumbnail(from: imageData, maxPixelSize: maxPixelSize) else {
            return nil
        }

        do {
            try thumbnailData.write(to: destURL, options: .atomic)
            return hash
        } catch {
            return nil
        }
    }

    private func loadSidecarArtwork(near trackURL: URL) -> Data? {
        let folder = trackURL.deletingLastPathComponent()
        for name in Self.sidecarFilenames {
            let candidate = folder.appendingPathComponent(name, isDirectory: false)
            if FileManager.default.fileExists(atPath: candidate.path),
               let data = try? Data(contentsOf: candidate),
               !data.isEmpty {
                return data
            }
        }
        return nil
    }

    private func sha256Prefix(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    private func makeJPEGThumbnail(from data: Data, maxPixelSize: Int) -> Data? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }

        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            return nil
        }

        let outData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            outData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }

        let encodeOptions: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.82
        ]
        CGImageDestinationAddImage(destination, cgImage, encodeOptions as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return outData as Data
    }
}
