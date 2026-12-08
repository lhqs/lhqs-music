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

public struct ImmersiveNowPlayingView: View {
    @Bindable var coordinator: PlayerCoordinator
    let artworkCache: ArtworkCache
    let onClose: () -> Void

    @State private var lyrics: ParsedLyrics?
    @State private var loadedTrackId: Int64?
    @State private var showQueue = false

    public init(
        coordinator: PlayerCoordinator,
        artworkCache: ArtworkCache,
        onClose: @escaping () -> Void
    ) {
        self.coordinator = coordinator
        self.artworkCache = artworkCache
        self.onClose = onClose
    }

    public var body: some View {
        let playback = coordinator.playback
        let queue = coordinator.queue
        let track = playback.currentTrack
        let isPlaying = playback.status == .playing
        let activeIdx = lyrics?.activeLineIndex(at: playback.currentTime)
        let totalDuration = max(playback.duration, 0)

        GeometryReader { geo in
            let artworkSize = min(max(geo.size.height * 0.38, 200), 300)

            VStack(spacing: 0) {
                // Top floating header
                HStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Image(systemName: isPlaying ? "waveform" : "music.note")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.8))
                        Text("沉浸播放")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(.white.opacity(0.85))
                        if let track {
                            Text("·")
                                .foregroundStyle(.white.opacity(0.4))
                            Text(track.fileExtension.uppercased())
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(.white.opacity(0.14)))
                                .foregroundStyle(.white.opacity(0.9))
                        }
                    }

                    Spacer()

                    Button {
                        showQueue.toggle()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "list.bullet")
                            if !queue.items.isEmpty {
                                Text("\(queue.items.count)")
                                    .monospacedDigit()
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(.white.opacity(showQueue ? 0.25 : 0.12)))
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showQueue, arrowEdge: .bottom) {
                        QueuePopoverView(coordinator: coordinator, artworkCache: artworkCache)
                    }

                    Button(action: onClose) {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.down")
                            Text("收起")
                        }
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(.white.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.escape, modifiers: [])
                }
                .padding(.horizontal, 28)
                .padding(.top, 16)
                .padding(.bottom, 10)

                // Main dual-column editorial layout
                HStack(spacing: 56) {
                    // Left Column: Hero Artwork + Metadata + Controls
                    VStack(spacing: 18) {
                        Spacer(minLength: 0)

                        ArtworkThumbnailView(
                            artworkHash: track?.artworkHash,
                            artworkCache: artworkCache,
                            size: artworkSize,
                            cornerRadius: 18,
                            showsShadow: false
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.55), radius: 32, x: 0, y: 16)
                        .scaleEffect(isPlaying ? 1.0 : 0.94)
                        .animation(.spring(response: 0.45, dampingFraction: 0.78), value: isPlaying)

                        VStack(spacing: 5) {
                            Text(track?.title ?? "未在播放")
                                .font(.title2)
                                .fontWeight(.bold)
                                .foregroundStyle(.white)
                                .lineLimit(1)

                            Text(track.map {
                                let artist = $0.artist.isEmpty ? "未知艺术家" : $0.artist
                                return $0.album.isEmpty ? artist : "\(artist) — \($0.album)"
                            } ?? "选择一首歌曲开始播放")
                                .font(.callout)
                                .foregroundStyle(.white.opacity(0.72))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: max(artworkSize + 40, 320))

                        VStack(spacing: 6) {
                            InteractiveSeekBar(
                                currentTime: playback.currentTime,
                                duration: totalDuration,
                                isEnabled: track != nil && totalDuration > 0,
                                trackColor: .white.opacity(0.18),
                                fillColor: .white
                            ) { target in
                                playback.seek(to: target)
                            }

                            HStack {
                                Text(formatTime(playback.currentTime))
                                Spacer()
                                Text(formatTime(totalDuration))
                            }
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.6))
                            .monospacedDigit()
                        }
                        .frame(width: max(artworkSize, 280))

                        HStack(spacing: 22) {
                            Button {
                                coordinator.cyclePlayMode()
                            } label: {
                                Image(systemName: playModeIcon(queue.playMode))
                                    .font(.body)
                                    .foregroundStyle(queue.playMode == .sequential ? .white.opacity(0.55) : .white)
                                    .frame(width: 28, height: 28)
                            }
                            .buttonStyle(.plain)

                            Button {
                                coordinator.playPrevious()
                            } label: {
                                Image(systemName: "backward.fill")
                                    .font(.title3)
                                    .foregroundStyle(.white.opacity(0.9))
                                    .frame(width: 34, height: 34)
                            }
                            .buttonStyle(.plain)
                            .disabled(queue.items.isEmpty)

                            Button {
                                playback.togglePlayPause()
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(.white)
                                        .frame(width: 52, height: 52)
                                        .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
                                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                        .font(.title2)
                                        .foregroundStyle(.black)
                                        .offset(x: isPlaying ? 0 : 1.5)
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(track == nil && queue.items.isEmpty)

                            Button {
                                coordinator.playNext()
                            } label: {
                                Image(systemName: "forward.fill")
                                    .font(.title3)
                                    .foregroundStyle(.white.opacity(0.9))
                                    .frame(width: 34, height: 34)
                            }
                            .buttonStyle(.plain)
                            .disabled(queue.items.isEmpty)

                            HStack(spacing: 6) {
                                Image(systemName: playback.volume <= 0.001 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.65))
                                Slider(
                                    value: Binding(
                                        get: { Double(playback.volume) },
                                        set: { playback.setVolume(Float($0)) }
                                    ),
                                    in: 0...1
                                )
                                .controlSize(.mini)
                                .tint(.white)
                                .frame(width: 64)
                            }
                        }

                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: max(artworkSize + 60, 340), maxHeight: .infinity)

                    // Right Column: Immersive Synced Lyrics
                    lyricsPanel(track: track, activeIdx: activeIdx)
                        .frame(maxWidth: 520, maxHeight: .infinity)
                }
                .frame(maxWidth: 1080, maxHeight: .infinity)
                .padding(.horizontal, 48)
                .padding(.bottom, 28)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .background {
                ambientBackdrop(for: track, size: geo.size)
            }
        }
        .ignoresSafeArea()
        .task(id: track?.id) {
            guard let track else {
                lyrics = nil
                loadedTrackId = nil
                return
            }
            if loadedTrackId == track.id { return }
            loadedTrackId = track.id
            lyrics = await LyricsLoader.loadLyrics(for: URL(fileURLWithPath: track.fullPath))
        }
    }

    @ViewBuilder
    private func ambientBackdrop(for track: TrackRow?, size: CGSize) -> some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.07, green: 0.08, blue: 0.13),
                    Color(red: 0.11, green: 0.10, blue: 0.18),
                    Color(red: 0.05, green: 0.05, blue: 0.09)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if let hash = track?.artworkHash,
               let nsImage = ThumbnailMemoryCache.shared.image(for: hash, artworkCache: artworkCache) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .blur(radius: 100)
                    .saturation(1.45)
                    .scaleEffect(1.25)
                    .opacity(0.65)
                    .animation(.easeInOut(duration: 0.7), value: hash)
            }

            LinearGradient(
                colors: [
                    .black.opacity(0.38),
                    .black.opacity(0.28),
                    .black.opacity(0.62)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    @ViewBuilder
    private func lyricsPanel(track: TrackRow?, activeIdx: Int?) -> some View {
        if track == nil {
            VStack(spacing: 12) {
                Image(systemName: "music.note")
                    .font(.system(size: 36))
                    .foregroundStyle(.white.opacity(0.35))
                Text("未在播放")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.6))
            }
        } else if let lyrics, !lyrics.lines.isEmpty {
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        Spacer().frame(height: 80)

                        ForEach(lyrics.lines) { line in
                            let isActive = (line.id == activeIdx)
                            Text(line.text)
                                .font(.system(size: isActive ? 25 : 19, weight: isActive ? .bold : .medium, design: .rounded))
                                .foregroundStyle(isActive ? Color.white : Color.white.opacity(0.32))
                                .shadow(color: isActive ? .white.opacity(0.22) : .clear, radius: 10)
                                .scaleEffect(isActive ? 1.0 : 0.96, anchor: .leading)
                                .animation(.easeOut(duration: 0.25), value: isActive)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    if let t = line.time {
                                        coordinator.playback.seek(to: t)
                                    }
                                }
                                .id(line.id)
                        }

                        Spacer().frame(height: 120)
                    }
                    .padding(.horizontal, 12)
                }
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black, location: 0.14),
                            .init(color: .black, location: 0.84),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .onChange(of: activeIdx) { _, newIdx in
                    if let newIdx {
                        withAnimation(.easeInOut(duration: 0.35)) {
                            proxy.scrollTo(newIdx, anchor: .center)
                        }
                    }
                }
            }
        } else {
            VStack(spacing: 14) {
                Image(systemName: "quote.bubble")
                    .font(.system(size: 36))
                    .foregroundStyle(.white.opacity(0.35))
                Text("纯音乐或暂无歌词")
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.7))
                Text("可将同名 .lrc 歌词文件置于音频同目录下")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.45))
            }
            .padding(32)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.white.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(.white.opacity(0.1), lineWidth: 0.5)
                    )
            )
        }
    }

    private func playModeIcon(_ mode: PlayMode) -> String {
        switch mode {
        case .sequential: "arrow.right"
        case .repeatAll: "repeat"
        case .shuffle: "shuffle"
        case .repeatOne: "repeat.1"
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
