import CryptoKit
import Foundation
import ImageIO
import os
import UniformTypeIdentifiers

public final class ArtworkCache: Sendable {
    public let cacheDirectory: URL
    public let maxPixelSize: Int

    private static let sidecarFilenames = [
        "cover.jpg", "cover.jpeg", "cover.png",
        "folder.jpg", "folder.jpeg", "folder.png",
        "album.jpg", "album.jpeg", "album.png"
    ]

    private static let hexLookup: [UInt8] = Array("0123456789abcdef".utf8)

    private struct State {
        var knownHashes: Set<String>
        var inFlightHashes: Set<String> = []
        var sidecarHashByFolder: [String: String?] = [:]
    }

    private let state: OSAllocatedUnfairLock<State>

    public init(cacheDirectory: URL, maxPixelSize: Int = 320) throws {
        self.cacheDirectory = cacheDirectory
        self.maxPixelSize = maxPixelSize
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)

        var existing = Set<String>()
        if let files = try? FileManager.default.contentsOfDirectory(atPath: cacheDirectory.path) {
            existing.reserveCapacity(files.count)
            for name in files where name.hasSuffix(".jpg") {
                existing.insert(String(name.dropLast(4)))
            }
        }
        self.state = OSAllocatedUnfairLock(initialState: State(knownHashes: existing))
    }

    public static func makeDefault() throws -> ArtworkCache {
        try ArtworkCache(cacheDirectory: AppPaths.artworkCacheDirectory())
    }

    public func resetSidecarCache() {
        state.withLock { $0.sidecarHashByFolder.removeAll(keepingCapacity: true) }
    }

    public func thumbnailURL(for hash: String) -> URL {
        cacheDirectory.appendingPathComponent("\(hash).jpg", isDirectory: false)
    }

    /// Fully concurrent artwork storage: hashing, ImageIO thumbnailing, and disk writes execute
    /// in parallel across all caller threads without actor serialization.
    public func storeArtwork(embeddedData: Data?, trackURL: URL) async -> String? {
        storeArtworkSync(embeddedData: embeddedData, trackURL: trackURL)
    }

    public func storeArtworkSync(embeddedData: Data?, trackURL: URL) -> String? {
        if let embeddedData, !embeddedData.isEmpty {
            return storeImageData(embeddedData)
        }

        let folderPath = trackURL.deletingLastPathComponent().path
        if let cachedResult = state.withLock({ $0.sidecarHashByFolder[folderPath] }) {
            return cachedResult
        }

        let resolvedHash: String?
        if let sidecarData = loadSidecarArtwork(inFolder: folderPath) {
            resolvedHash = storeImageData(sidecarData)
        } else {
            resolvedHash = nil
        }

        state.withLock { $0.sidecarHashByFolder[folderPath] = resolvedHash }
        return resolvedHash
    }

    private func storeImageData(_ imageData: Data) -> String? {
        let hash = sha256Prefix(imageData)

        // Lock-protected fast check: skip work if already cached or currently being generated
        enum Claim {
            case alreadyCached
            case shouldGenerate
            case inFlightElsewhere
        }
        let claim: Claim = state.withLock { s in
            if s.knownHashes.contains(hash) {
                return .alreadyCached
            }
            if s.inFlightHashes.contains(hash) {
                return .inFlightElsewhere
            }
            s.inFlightHashes.insert(hash)
            return .shouldGenerate
        }

        switch claim {
        case .alreadyCached, .inFlightElsewhere:
            return hash
        case .shouldGenerate:
            break
        }

        let destURL = thumbnailURL(for: hash)
        let ok = writeThumbnail(from: imageData, to: destURL, maxPixelSize: maxPixelSize)
        state.withLock { s in
            s.inFlightHashes.remove(hash)
            if ok {
                s.knownHashes.insert(hash)
            }
        }
        return ok ? hash : nil
    }

    private func loadSidecarArtwork(inFolder folderPath: String) -> Data? {
        let prefix = folderPath.hasSuffix("/") ? folderPath : folderPath + "/"
        for name in Self.sidecarFilenames {
            let candidatePath = prefix + name
            var st = Darwin.stat()
            let statRC: Int32 = candidatePath.withCString { stat($0, &st) }
            if statRC == 0, st.st_size > 0,
               let data = try? Data(contentsOf: URL(fileURLWithPath: candidatePath)),
               !data.isEmpty {
                return data
            }
        }
        return nil
    }

    private func sha256Prefix(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        var out = [UInt8](repeating: 0, count: 32)
        var i = 0
        for byte in digest.prefix(16) {
            out[i] = Self.hexLookup[Int(byte >> 4)]
            out[i + 1] = Self.hexLookup[Int(byte & 0x0F)]
            i += 2
        }
        return String(decoding: out, as: UTF8.self)
    }

    private func writeThumbnail(from data: Data, to destURL: URL, maxPixelSize: Int) -> Bool {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return false
        }

        // Inspect header dimensions once (0.01ms) for both small-JPEG zero-copy fast path and DCT subsampling
        var subsampleFactor = 1
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let w = props[kCGImagePropertyPixelWidth] as? Int,
           let h = props[kCGImagePropertyPixelHeight] as? Int,
           w > 0, h > 0 {
            let maxDim = max(w, h)
            if maxDim <= maxPixelSize,
               let uti = CGImageSourceGetType(source) as String?,
               uti == UTType.jpeg.identifier {
                let orientation = (props[kCGImagePropertyOrientation] as? Int) ?? 1
                if orientation == 1 {
                    return (try? data.write(to: destURL)) != nil
                }
            }
            if maxDim >= maxPixelSize * 4 {
                subsampleFactor = 4
            } else if maxDim >= maxPixelSize * 2 {
                subsampleFactor = 2
            }
        }

        var thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: false,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        if subsampleFactor > 1 {
            thumbOptions[kCGImageSourceSubsampleFactor] = subsampleFactor
        }
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            return false
        }

        guard let destination = CGImageDestinationCreateWithURL(
            destURL as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return false
        }

        let encodeOptions: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.80
        ]
        CGImageDestinationAddImage(destination, cgImage, encodeOptions as CFDictionary)
        return CGImageDestinationFinalize(destination)
    }
}
