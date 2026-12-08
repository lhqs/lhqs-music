import AppKit
import Core
import SwiftUI

@MainActor
final class ThumbnailMemoryCache {
    static let shared = ThumbnailMemoryCache()

    private let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 400
        return c
    }()

    func image(for hash: String, artworkCache: ArtworkCache) -> NSImage? {
        let key = hash as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let url = artworkCache.thumbnailURL(for: hash)
        guard let image = NSImage(contentsOf: url) else {
            return nil
        }
        cache.setObject(image, forKey: key)
        return image
    }
}

public struct ArtworkThumbnailView: View {
    let artworkHash: String?
    let artworkCache: ArtworkCache
    var size: CGFloat = 32
    var cornerRadius: CGFloat?
    var showsShadow: Bool = false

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

    public var body: some View {
        Group {
            if let hash = artworkHash,
               let nsImage = ThumbnailMemoryCache.shared.image(for: hash, artworkCache: artworkCache) {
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
    }
}
