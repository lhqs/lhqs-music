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

    public init(artworkHash: String?, artworkCache: ArtworkCache, size: CGFloat = 32) {
        self.artworkHash = artworkHash
        self.artworkCache = artworkCache
        self.size = size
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
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.secondary.opacity(0.15))
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.45))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}
