import AppKit
import Core
import SwiftUI

public struct FormatBadge: View {
    let ext: String

    public init(_ ext: String) {
        self.ext = ext.uppercased()
    }

    private var isLossless: Bool {
        ["FLAC", "ALAC", "WAV", "AIFF", "AIF", "CAF"].contains(ext)
    }

    public var body: some View {
        Text(ext)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(isLossless ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.12))
            )
            .foregroundStyle(isLossless ? Color.accentColor : Color.secondary)
    }
}

public struct InteractiveSeekBar: View {
    let currentTime: Double
    let duration: Double
    let isEnabled: Bool
    var trackColor: Color = Color.primary.opacity(0.12)
    var fillColor: Color = Color.accentColor
    let onSeek: (Double) -> Void

    @State private var isHovering = false
    @State private var isDragging = false
    @State private var dragProgress: Double = 0

    public init(
        currentTime: Double,
        duration: Double,
        isEnabled: Bool,
        trackColor: Color = Color.primary.opacity(0.12),
        fillColor: Color = Color.accentColor,
        onSeek: @escaping (Double) -> Void
    ) {
        self.currentTime = currentTime
        self.duration = duration
        self.isEnabled = isEnabled
        self.trackColor = trackColor
        self.fillColor = fillColor
        self.onSeek = onSeek
    }

    private var progress: Double {
        if isDragging { return dragProgress }
        guard duration > 0 else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    public var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let trackHeight: CGFloat = (isHovering || isDragging) ? 6 : 4
            let thumbSize: CGFloat = (isHovering || isDragging) ? 12 : 0

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(trackColor)
                    .frame(height: trackHeight)

                Capsule()
                    .fill(isEnabled ? fillColor : Color.secondary.opacity(0.4))
                    .frame(width: max(0, width * progress), height: trackHeight)

                if isEnabled && thumbSize > 0 {
                    Circle()
                        .fill(Color.white)
                        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                        .frame(width: thumbSize, height: thumbSize)
                        .offset(x: min(max(0, width * progress - thumbSize / 2), width - thumbSize))
                }
            }
            .frame(height: 16)
            .contentShape(Rectangle())
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.15)) {
                    isHovering = hovering && isEnabled
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard isEnabled, duration > 0 else { return }
                        isDragging = true
                        dragProgress = min(max(value.location.x / width, 0), 1)
                    }
                    .onEnded { value in
                        guard isEnabled, duration > 0 else {
                            isDragging = false
                            return
                        }
                        let finalProgress = min(max(value.location.x / width, 0), 1)
                        isDragging = false
                        onSeek(finalProgress * duration)
                    }
            )
        }
        .frame(height: 16)
    }
}

public struct TrackListRow: View {
    let track: TrackRow
    let index: Int?
    let subtitle: String?
    let trailingText: String?
    let isPlaying: Bool
    let showArtwork: Bool
    let artworkCache: ArtworkCache
    let playlists: [PlaylistSummary]
    let onPlay: () -> Void
    let onEnqueue: () -> Void
    let onAddToPlaylist: (Int64) -> Void
    let onInspect: (() -> Void)?

    @State private var isHovering = false

    public init(
        track: TrackRow,
        index: Int? = nil,
        subtitle: String? = nil,
        trailingText: String? = nil,
        isPlaying: Bool,
        showArtwork: Bool = true,
        artworkCache: ArtworkCache,
        playlists: [PlaylistSummary] = [],
        onPlay: @escaping () -> Void,
        onEnqueue: @escaping () -> Void,
        onAddToPlaylist: @escaping (Int64) -> Void,
        onInspect: (() -> Void)? = nil
    ) {
        self.track = track
        self.index = index
        self.subtitle = subtitle
        self.trailingText = trailingText
        self.isPlaying = isPlaying
        self.showArtwork = showArtwork
        self.artworkCache = artworkCache
        self.playlists = playlists
        self.onPlay = onPlay
        self.onEnqueue = onEnqueue
        self.onAddToPlaylist = onAddToPlaylist
        self.onInspect = onInspect
    }

    public var body: some View {
        HStack(spacing: 12) {
            if let index {
                Group {
                    if isPlaying {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                    } else if isHovering {
                        Button(action: onPlay) {
                            Image(systemName: "play.fill")
                                .font(.caption)
                                .foregroundStyle(Color.accentColor)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text("\(index + 1)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                .frame(width: 26, alignment: .center)
            }

            if showArtwork {
                ZStack {
                    ArtworkThumbnailView(
                        artworkHash: track.artworkHash,
                        artworkCache: artworkCache,
                        size: 34,
                        cornerRadius: 6
                    )
                    if isPlaying && index == nil {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.black.opacity(0.45))
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.caption2)
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 34, height: 34)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.callout)
                    .fontWeight(isPlaying ? .semibold : .regular)
                    .foregroundStyle(isPlaying ? Color.accentColor : .primary)
                    .lineLimit(1)

                let resolvedSubtitle = subtitle ?? (track.artist.isEmpty ? "未知艺术家" : track.artist)
                Text(resolvedSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            FormatBadge(track.fileExtension)

            if let trailingText {
                Text(trailingText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(track.formattedDuration)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(width: 44, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    isPlaying
                        ? Color.accentColor.opacity(0.08)
                        : (isHovering ? Color.primary.opacity(0.05) : Color.clear)
                )
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering
        }
        .onTapGesture(count: 2) {
            onPlay()
        }
        .contextMenu {
            Button("播放", action: onPlay)
            Button("添加到播放队列", action: onEnqueue)
            if !playlists.isEmpty {
                Menu("添加到播放列表") {
                    ForEach(playlists) { playlist in
                        Button(playlist.name) {
                            onAddToPlaylist(playlist.id)
                        }
                    }
                }
            }
            Divider()
            if let onInspect {
                Button("曲目详情 / 编辑标签与波形…", action: onInspect)
            }
            Button("在 Finder 中显示") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: track.fullPath)])
            }
        }
    }
}
