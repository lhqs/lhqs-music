import AppKit
import Core
import CoreImage
import ImageIO
import SwiftUI

@MainActor
final class ThumbnailMemoryCache {
    static let shared = ThumbnailMemoryCache()

    private let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 2000
        c.totalCostLimit = 96 * 1024 * 1024
        return c
    }()

    private let blurredCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 64
        return c
    }()

    private var missingHashes: Set<String> = []
    private var inFlightTasks: [String: Task<CGImage?, Never>] = [:]
    private var inFlightBlurTasks: [String: Task<CGImage?, Never>] = [:]

    /// Pure O(1) RAM lookup — NEVER touches disk on the Main Thread!
    func cachedImage(for hash: String) -> NSImage? {
        cache.object(forKey: hash as NSString)
    }

    func cachedBlurredBackdrop(for hash: String) -> NSImage? {
        blurredCache.object(forKey: hash as NSString)
    }

    func isKnownMissing(_ hash: String) -> Bool {
        missingHashes.contains(hash)
    }

    /// Asynchronously loads & pre-decodes thumbnail off the Main Thread with request deduplication.
    func loadImage(for hash: String, artworkCache: ArtworkCache) async -> NSImage? {
        if let cached = cache.object(forKey: hash as NSString) {
            return cached
        }
        if missingHashes.contains(hash) {
            return nil
        }
        let task: Task<CGImage?, Never>
        if let existingTask = inFlightTasks[hash] {
            task = existingTask
        } else {
            let url = artworkCache.thumbnailURL(for: hash)
            let created = Task.detached(priority: .userInitiated) { () -> CGImage? in
                Self.decodeThumbnailCGImage(at: url)
            }
            inFlightTasks[hash] = created
            task = created
        }

        let cgImage = await task.value
        inFlightTasks.removeValue(forKey: hash)

        if let cached = cache.object(forKey: hash as NSString) {
            return cached
        }
        if let cgImage {
            let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
            let cost = cgImage.width * cgImage.height * 4
            cache.setObject(nsImage, forKey: hash as NSString, cost: max(cost, 1024))
            return nsImage
        } else {
            missingHashes.insert(hash)
            return nil
        }
    }

    /// Pre-downscales & blurs cover artwork ONCE to a tiny 48x48 bitmap so full-screen backdrop
    /// rendering uses hardware bilinear upscaling instead of an expensive radius-100 Retina blur!
    func loadBlurredBackdrop(for hash: String, artworkCache: ArtworkCache) async -> NSImage? {
        if let cached = blurredCache.object(forKey: hash as NSString) {
            return cached
        }
        if missingHashes.contains(hash) {
            return nil
        }
        let task: Task<CGImage?, Never>
        if let existingTask = inFlightBlurTasks[hash] {
            task = existingTask
        } else {
            let url = artworkCache.thumbnailURL(for: hash)
            let created = Task.detached(priority: .userInitiated) { () -> CGImage? in
                Self.makeBlurredBackdropCGImage(at: url)
            }
            inFlightBlurTasks[hash] = created
            task = created
        }

        let cgImage = await task.value
        inFlightBlurTasks.removeValue(forKey: hash)

        if let cached = blurredCache.object(forKey: hash as NSString) {
            return cached
        }
        if let cgImage {
            let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
            blurredCache.setObject(nsImage, forKey: hash as NSString)
            return nsImage
        }
        return nil
    }

    nonisolated private static func decodeThumbnailCGImage(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceShouldCache: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary)
    }

    nonisolated(unsafe) private static let sharedCIContext = CIContext(options: [
        .useSoftwareRenderer: false,
        .cacheIntermediates: false
    ])

    nonisolated private static func makeBlurredBackdropCGImage(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        // Downsample to 48px max first, then apply small Gaussian blur (equivalent to radius 100 on 1600px!)
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 48,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let smallCG = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            return nil
        }

        let ciImage = CIImage(cgImage: smallCG)
            .clampedToExtent()
            .applyingGaussianBlur(sigma: 4.5)
            .cropped(to: ciImageExtent(for: smallCG))

        return sharedCIContext.createCGImage(ciImage, from: ciImage.extent) ?? smallCG
    }

    nonisolated private static func ciImageExtent(for cgImage: CGImage) -> CGRect {
        CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height)
    }
}

public struct ArtworkThumbnailView: View {
    let artworkHash: String?
    let artworkCache: ArtworkCache
    var size: CGFloat = 32
    var cornerRadius: CGFloat?
    var showsShadow: Bool = false

    @State private var loadedImage: NSImage?
    @State private var loadedHash: String?

    public init(
        artworkHash: String?,
        artworkCache: ArtworkCache,
        size: CGFloat = 32,
        cornerRadius: CGFloat? = nil,
        showsShadow: Bool = false
    ) {
        self.artworkHash = artworkHash
        self.artworkCache = artworkCache
        self.size = size
        self.cornerRadius = cornerRadius
        self.showsShadow = showsShadow
    }

    private var resolvedRadius: CGFloat {
        cornerRadius ?? (size >= 80 ? 10 : (size >= 40 ? 7 : 5))
    }

    private var resolvedImage: NSImage? {
        guard let hash = artworkHash else { return nil }
        if loadedHash == hash, let loadedImage {
            return loadedImage
        }
        return ThumbnailMemoryCache.shared.cachedImage(for: hash)
    }

    public var body: some View {
        Group {
            if let nsImage = resolvedImage {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    LinearGradient(
                        colors: [
                            Color.accentColor.opacity(0.14),
                            Color.secondary.opacity(0.12)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.4, weight: .medium))
                        .foregroundStyle(.secondary.opacity(0.8))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: resolvedRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: resolvedRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .shadow(
            color: showsShadow ? Color.black.opacity(0.18) : .clear,
            radius: showsShadow ? max(4, size * 0.08) : 0,
            x: 0,
            y: showsShadow ? 3 : 0
        )
        .task(id: artworkHash) {
            guard let hash = artworkHash else {
                loadedImage = nil
                loadedHash = nil
                return
            }
            if let cached = ThumbnailMemoryCache.shared.cachedImage(for: hash) {
                loadedImage = cached
                loadedHash = hash
                return
            }
            if ThumbnailMemoryCache.shared.isKnownMissing(hash) {
                loadedImage = nil
                loadedHash = hash
                return
            }
            let img = await ThumbnailMemoryCache.shared.loadImage(for: hash, artworkCache: artworkCache)
            loadedImage = img
            loadedHash = hash
        }
    }
}
