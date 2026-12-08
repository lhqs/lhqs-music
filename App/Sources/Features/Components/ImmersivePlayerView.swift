import Core
import SwiftUI

public enum ImmersiveLayoutMode: String, CaseIterable, Identifiable, Sendable {
    case standard = "标准"
    case vinyl = "黑胶"
    case lyricsFocus = "歌词"

    public var id: String { rawValue }
}

public enum ImmersiveVisualStyle: String, CaseIterable, Identifiable, Sendable {
    case classicFlow = "经典流光"
    case stageLight = "神光模式"
    case auroraWave = "极光律动"
    case stardust = "星尘微光"
    case neonGlow = "霓虹夜幕"
    case galleryPaper = "美术馆纸韵"

    public var id: String { rawValue }

    var isLight: Bool { self == .galleryPaper }

    var primaryText: Color {
        isLight ? Color(red: 0.10, green: 0.10, blue: 0.12) : .white
    }

    var secondaryText: Color {
        isLight ? Color(red: 0.10, green: 0.10, blue: 0.12).opacity(0.62) : .white.opacity(0.68)
    }

    var inactiveLyricText: Color {
        isLight ? Color(red: 0.10, green: 0.10, blue: 0.12).opacity(0.26) : .white.opacity(0.30)
    }

    var activeLyricText: Color {
        switch self {
        case .classicFlow: .white
        case .stageLight: Color(red: 1.0, green: 0.92, blue: 0.84)
        case .auroraWave: Color(red: 0.56, green: 0.97, blue: 0.88)
        case .stardust: Color(red: 1.0, green: 0.84, blue: 0.62)
        case .neonGlow: Color(red: 0.96, green: 0.68, blue: 1.0)
        case .galleryPaper: Color(red: 0.08, green: 0.08, blue: 0.10)
        }
    }

    var lyricGlowColor: Color {
        switch self {
        case .classicFlow: .white.opacity(0.22)
        case .stageLight: Color(red: 1.0, green: 0.42, blue: 0.28).opacity(0.55)
        case .auroraWave: Color(red: 0.30, green: 0.92, blue: 0.80).opacity(0.45)
        case .stardust: Color(red: 1.0, green: 0.72, blue: 0.35).opacity(0.42)
        case .neonGlow: Color(red: 0.92, green: 0.32, blue: 0.95).opacity(0.65)
        case .galleryPaper: .clear
        }
    }

    var accentFill: Color {
        switch self {
        case .classicFlow: .white
        case .stageLight: Color(red: 1.0, green: 0.46, blue: 0.36)
        case .auroraWave: Color(red: 0.38, green: 0.93, blue: 0.83)
        case .stardust: Color(red: 0.99, green: 0.75, blue: 0.44)
        case .neonGlow: Color(red: 0.92, green: 0.42, blue: 0.98)
        case .galleryPaper: Color(red: 0.12, green: 0.12, blue: 0.15)
        }
    }

    var playButtonForeground: Color {
        switch self {
        case .classicFlow: .black
        case .galleryPaper: .white
        default: .white
        }
    }

    var pillBackground: Color {
        isLight ? Color.black.opacity(0.07) : Color.white.opacity(0.13)
    }

    var pillActiveBackground: Color {
        isLight ? Color.black.opacity(0.15) : Color.white.opacity(0.25)
    }

    var trackBarBackground: Color {
        isLight ? Color.black.opacity(0.12) : Color.white.opacity(0.18)
    }

    var cardRimColor: Color {
        isLight ? Color.black.opacity(0.10) : Color.white.opacity(0.16)
    }
}

public struct ImmersiveNowPlayingView: View {
    @Bindable var coordinator: PlayerCoordinator
    let artworkCache: ArtworkCache
    let onClose: () -> Void

    @AppStorage("immersiveLayoutMode") private var layoutRaw: String = ImmersiveLayoutMode.standard.rawValue
    @AppStorage("immersiveVisualStyle") private var styleRaw: String = ImmersiveVisualStyle.classicFlow.rawValue

    @State private var lyrics: ParsedLyrics?
    @State private var loadedTrackId: Int64?
    @State private var showQueue = false
    @State private var showModePicker = false

    private var layoutMode: ImmersiveLayoutMode {
        ImmersiveLayoutMode(rawValue: layoutRaw) ?? .standard
    }

    private var style: ImmersiveVisualStyle {
        ImmersiveVisualStyle(rawValue: styleRaw) ?? .classicFlow
    }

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

        GeometryReader { geo in
            VStack(spacing: 0) {
                topFloatingHeader(track: track, isPlaying: isPlaying, queueCount: queue.items.count)

                Group {
                    switch layoutMode {
                    case .standard:
                        standardLayout(
                            track: track,
                            isPlaying: isPlaying,
                            activeIdx: activeIdx,
                            size: geo.size
                        )
                    case .vinyl:
                        vinylTurntableLayout(
                            track: track,
                            isPlaying: isPlaying,
                            activeIdx: activeIdx,
                            size: geo.size
                        )
                    case .lyricsFocus:
                        lyricsFocusLayout(
                            track: track,
                            isPlaying: isPlaying,
                            activeIdx: activeIdx,
                            size: geo.size
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .background {
                ImmersiveStageBackdrop(
                    style: style,
                    artworkHash: track?.artworkHash,
                    artworkCache: artworkCache,
                    isPlaying: isPlaying,
                    size: geo.size
                )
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

    // MARK: - Top Header

    private func topFloatingHeader(track: TrackRow?, isPlaying: Bool, queueCount: Int) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: isPlaying ? "waveform" : "music.note")
                    .font(.caption)
                    .foregroundStyle(style.secondaryText)
                Text("沉浸播放")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(style.primaryText.opacity(0.9))
                if let track {
                    Text("·")
                        .foregroundStyle(style.secondaryText.opacity(0.6))
                    Text(track.fileExtension.uppercased())
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(style.pillBackground))
                        .foregroundStyle(style.primaryText.opacity(0.9))
                }
            }

            Spacer()

            Button {
                showModePicker.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                    Text("播放器模式")
                }
                .font(.caption)
                .foregroundStyle(style.primaryText.opacity(0.92))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(showModePicker ? style.pillActiveBackground : style.pillBackground))
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showModePicker, arrowEdge: .bottom) {
                PlayerModePopover(
                    layoutMode: Binding(
                        get: { layoutMode },
                        set: { newMode in
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
                                layoutRaw = newMode.rawValue
                            }
                        }
                    ),
                    visualStyle: Binding(
                        get: { style },
                        set: { newStyle in
                            withAnimation(.easeInOut(duration: 0.35)) {
                                styleRaw = newStyle.rawValue
                            }
                        }
                    )
                )
            }

            Button {
                showQueue.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "list.bullet")
                    if queueCount > 0 {
                        Text("\(queueCount)")
                            .monospacedDigit()
                    }
                }
                .font(.caption)
                .foregroundStyle(style.primaryText.opacity(0.92))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(showQueue ? style.pillActiveBackground : style.pillBackground))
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
                .foregroundStyle(style.primaryText.opacity(0.95))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(style.pillBackground))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.escape, modifiers: [])
        }
        .padding(.horizontal, 28)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    // MARK: - Layout 1: Standard Dual-Column

    private func standardLayout(track: TrackRow?, isPlaying: Bool, activeIdx: Int?, size: CGSize) -> some View {
        let artworkSize = min(max(size.height * 0.38, 200), 300)
        return HStack(spacing: 56) {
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
                        .strokeBorder(style.cardRimColor, lineWidth: 1)
                )
                .shadow(
                    color: style.isLight ? .black.opacity(0.16) : .black.opacity(0.55),
                    radius: style.isLight ? 24 : 32,
                    x: 0,
                    y: style.isLight ? 12 : 16
                )
                .scaleEffect(isPlaying ? 1.0 : 0.94)
                .animation(.spring(response: 0.45, dampingFraction: 0.78), value: isPlaying)

                trackMetadataView(track: track, alignment: .center, maxWidth: max(artworkSize + 40, 320))
                seekBarCluster(track: track, width: max(artworkSize, 280))
                transportControls(track: track, isPlaying: isPlaying)

                Spacer(minLength: 0)
            }
            .frame(maxWidth: max(artworkSize + 60, 340), maxHeight: .infinity)

            lyricsScrollPanel(track: track, activeIdx: activeIdx, centered: false)
                .frame(maxWidth: 520, maxHeight: .infinity)
        }
        .frame(maxWidth: 1080, maxHeight: .infinity)
        .padding(.horizontal, 48)
        .padding(.bottom, 28)
    }

    // MARK: - Layout 2: Vinyl Turntable Stage

    private func vinylTurntableLayout(track: TrackRow?, isPlaying: Bool, activeIdx: Int?, size: CGSize) -> some View {
        let discSize = min(max(size.height * 0.42, 240), 340)
        let activeLyricText: String? = {
            guard let lyrics, lyrics.isSynced, let activeIdx, lyrics.lines.indices.contains(activeIdx) else {
                return nil
            }
            let text = lyrics.lines[activeIdx].text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }()

        return VStack(spacing: 18) {
            Spacer(minLength: 0)

            ZStack(alignment: .topTrailing) {
                // Rotating Vinyl Disc
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isPlaying)) { context in
                    let angle = isPlaying ? (context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 16) / 16) * 360 : 0
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [
                                        Color(white: 0.16),
                                        Color(white: 0.05),
                                        Color(white: 0.11),
                                        Color(white: 0.04)
                                    ],
                                    center: .center,
                                    startRadius: discSize * 0.18,
                                    endRadius: discSize * 0.52
                                )
                            )
                            .frame(width: discSize, height: discSize)
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1.2)
                            )
                            .shadow(color: .black.opacity(0.6), radius: 32, y: 16)

                        ForEach([0.33, 0.38, 0.43, 0.47], id: \.self) { ratio in
                            Circle()
                                .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.6)
                                .frame(width: discSize * ratio * 2, height: discSize * ratio * 2)
                        }

                        ArtworkThumbnailView(
                            artworkHash: track?.artworkHash,
                            artworkCache: artworkCache,
                            size: discSize * 0.54,
                            cornerRadius: discSize * 0.27,
                            showsShadow: false
                        )
                        .overlay(
                            Circle()
                                .strokeBorder(style.accentFill.opacity(0.55), lineWidth: 2)
                        )

                        Circle()
                            .fill(Color(white: 0.10))
                            .frame(width: 14, height: 14)
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8)
                            )
                    }
                    .rotationEffect(.degrees(angle))
                }

                // Animated Tonearm
                TonearmView(isPlaying: isPlaying, accent: style.accentFill)
                    .offset(x: 42, y: -12)
            }
            .frame(width: discSize + 60, height: discSize)

            trackMetadataView(track: track, alignment: .center, maxWidth: 460)

            if let activeLyricText {
                Text(activeLyricText)
                    .font(.system(size: 16, weight: .medium, design: .rounded))
                    .foregroundStyle(style.activeLyricText)
                    .shadow(color: style.lyricGlowColor, radius: 8)
                    .lineLimit(1)
                    .transition(.opacity)
                    .id(activeLyricText)
            }

            seekBarCluster(track: track, width: min(max(size.width * 0.42, 340), 480))
            transportControls(track: track, isPlaying: isPlaying)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 40)
        .padding(.bottom, 28)
    }

    // MARK: - Layout 3: Lyrics Focus Stage

    private func lyricsFocusLayout(track: TrackRow?, isPlaying: Bool, activeIdx: Int?, size: CGSize) -> some View {
        VStack(spacing: 12) {
            lyricsScrollPanel(track: track, activeIdx: activeIdx, centered: true)
                .frame(maxWidth: 820, maxHeight: .infinity)

            // Compact Floating Bottom Dock
            HStack(spacing: 18) {
                HStack(spacing: 10) {
                    ArtworkThumbnailView(
                        artworkHash: track?.artworkHash,
                        artworkCache: artworkCache,
                        size: 42,
                        cornerRadius: 8
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track?.title ?? "未在播放")
                            .font(.callout)
                            .fontWeight(.semibold)
                            .foregroundStyle(style.primaryText)
                            .lineLimit(1)
                        Text(track.map { $0.artist.isEmpty ? "未知艺术家" : $0.artist } ?? "选择歌曲")
                            .font(.caption)
                            .foregroundStyle(style.secondaryText)
                            .lineLimit(1)
                    }
                }
                .frame(width: 220, alignment: .leading)

                seekBarCluster(track: track, width: min(max(size.width * 0.28, 220), 360))

                transportControls(track: track, isPlaying: isPlaying, compact: true)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(style.pillBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(style.cardRimColor, lineWidth: 0.5)
                    )
            )
            .padding(.horizontal, 36)
            .padding(.bottom, 24)
        }
    }

    // MARK: - Shared Subviews

    private func trackMetadataView(track: TrackRow?, alignment: HorizontalAlignment, maxWidth: CGFloat) -> some View {
        VStack(alignment: alignment, spacing: 5) {
            Text(track?.title ?? "未在播放")
                .font(.title2)
                .fontWeight(.bold)
                .foregroundStyle(style.primaryText)
                .lineLimit(1)

            Text(track.map {
                let artist = $0.artist.isEmpty ? "未知艺术家" : $0.artist
                return $0.album.isEmpty ? artist : "\(artist) — \($0.album)"
            } ?? "选择一首歌曲开始播放")
                .font(.callout)
                .foregroundStyle(style.secondaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: maxWidth)
    }

    private func seekBarCluster(track: TrackRow?, width: CGFloat) -> some View {
        let playback = coordinator.playback
        let totalDuration = max(playback.duration, 0)
        return VStack(spacing: 6) {
            InteractiveSeekBar(
                currentTime: playback.currentTime,
                duration: totalDuration,
                isEnabled: track != nil && totalDuration > 0,
                trackColor: style.trackBarBackground,
                fillColor: style.accentFill
            ) { target in
                playback.seek(to: target)
            }

            HStack {
                Text(formatTime(playback.currentTime))
                Spacer()
                Text(formatTime(totalDuration))
            }
            .font(.caption2)
            .foregroundStyle(style.secondaryText)
            .monospacedDigit()
        }
        .frame(width: width)
    }

    private func transportControls(track: TrackRow?, isPlaying: Bool, compact: Bool = false) -> some View {
        let playback = coordinator.playback
        let queue = coordinator.queue
        let spacing: CGFloat = compact ? 16 : 22
        let playButtonSize: CGFloat = compact ? 40 : 52

        return HStack(spacing: spacing) {
            Button {
                coordinator.cyclePlayMode()
            } label: {
                Image(systemName: playModeIcon(queue.playMode))
                    .font(.body)
                    .foregroundStyle(queue.playMode == .sequential ? style.secondaryText : style.accentFill)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)

            Button {
                coordinator.playPrevious()
            } label: {
                Image(systemName: "backward.fill")
                    .font(compact ? .body : .title3)
                    .foregroundStyle(style.primaryText.opacity(0.9))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .disabled(queue.items.isEmpty)

            Button {
                playback.togglePlayPause()
            } label: {
                ZStack {
                    Circle()
                        .fill(style.accentFill)
                        .frame(width: playButtonSize, height: playButtonSize)
                        .shadow(color: .black.opacity(0.24), radius: 10, y: 4)
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(compact ? .body : .title2)
                        .foregroundStyle(style.playButtonForeground)
                        .offset(x: isPlaying ? 0 : 1.5)
                }
            }
            .buttonStyle(.plain)
            .disabled(track == nil && queue.items.isEmpty)

            Button {
                coordinator.playNext()
            } label: {
                Image(systemName: "forward.fill")
                    .font(compact ? .body : .title3)
                    .foregroundStyle(style.primaryText.opacity(0.9))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .disabled(queue.items.isEmpty)

            if !compact {
                HStack(spacing: 6) {
                    Image(systemName: playback.volume <= 0.001 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.caption)
                        .foregroundStyle(style.secondaryText)
                    Slider(
                        value: Binding(
                            get: { Double(playback.volume) },
                            set: { playback.setVolume(Float($0)) }
                        ),
                        in: 0...1
                    )
                    .controlSize(.mini)
                    .tint(style.accentFill)
                    .frame(width: 64)
                }
            }
        }
    }

    @ViewBuilder
    private func lyricsScrollPanel(track: TrackRow?, activeIdx: Int?, centered: Bool) -> some View {
        if track == nil {
            VStack(spacing: 12) {
                Image(systemName: "music.note")
                    .font(.system(size: 36))
                    .foregroundStyle(style.secondaryText.opacity(0.6))
                Text("未在播放")
                    .font(.title3)
                    .foregroundStyle(style.secondaryText)
            }
        } else if let lyrics, !lyrics.lines.isEmpty {
            let activeFontSize: CGFloat = centered ? 34 : 25
            let inactiveFontSize: CGFloat = centered ? 22 : 19

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: centered ? .center : .leading, spacing: centered ? 26 : 20) {
                        Spacer().frame(height: centered ? 120 : 80)

                        ForEach(lyrics.lines) { line in
                            let isActive = (line.id == activeIdx)
                            Text(line.text)
                                .font(.system(size: isActive ? activeFontSize : inactiveFontSize, weight: isActive ? .bold : .medium, design: .rounded))
                                .foregroundStyle(isActive ? style.activeLyricText : style.inactiveLyricText)
                                .shadow(color: isActive ? style.lyricGlowColor : .clear, radius: 14)
                                .multilineTextAlignment(centered ? .center : .leading)
                                .scaleEffect(isActive ? 1.0 : 0.95, anchor: centered ? .center : .leading)
                                .animation(.easeOut(duration: 0.25), value: isActive)
                                .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    if let t = line.time {
                                        coordinator.playback.seek(to: t)
                                    }
                                }
                                .id(line.id)
                        }

                        Spacer().frame(height: centered ? 160 : 120)
                    }
                    .padding(.horizontal, 16)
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
            VStack(spacing: 12) {
                Text("纯音乐，请欣赏")
                    .font(.system(size: centered ? 42 : 28, weight: .bold, design: .rounded))
                    .foregroundStyle(style.primaryText.opacity(0.88))
                    .shadow(color: style.lyricGlowColor, radius: 16)
                Text("未检测到同步歌词文件")
                    .font(.callout)
                    .foregroundStyle(style.secondaryText)
            }
            .multilineTextAlignment(.center)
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

// MARK: - Animated Tonearm

private struct TonearmView: View {
    let isPlaying: Bool
    let accent: Color

    var body: some View {
        ZStack(alignment: .top) {
            // Pivot base
            Circle()
                .fill(Color(white: 0.25))
                .frame(width: 28, height: 28)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                .shadow(color: .black.opacity(0.45), radius: 6, y: 3)

            // Arm shaft
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.85), Color(white: 0.52)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: 5, height: 118)
                .offset(y: 14)

            // Cartridge head
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(accent)
                .frame(width: 14, height: 22)
                .offset(x: -3, y: 126)
                .rotationEffect(.degrees(18), anchor: .top)
        }
        .rotationEffect(.degrees(isPlaying ? 16 : -8), anchor: UnitPoint(x: 0.5, y: 0.1))
        .animation(.spring(response: 0.65, dampingFraction: 0.78), value: isPlaying)
    }
}

// MARK: - Procedural Animated Stage Backdrop

private struct ImmersiveStageBackdrop: View {
    let style: ImmersiveVisualStyle
    let artworkHash: String?
    let artworkCache: ArtworkCache
    let isPlaying: Bool
    let size: CGSize

    var body: some View {
        ZStack {
            baseGradient

            if let hash = artworkHash,
               let nsImage = ThumbnailMemoryCache.shared.image(for: hash, artworkCache: artworkCache) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .blur(radius: 100)
                    .saturation(style.isLight ? 0.55 : 1.45)
                    .scaleEffect(1.25)
                    .opacity(artworkOpacity)
                    .animation(.easeInOut(duration: 0.7), value: hash)
            }

            proceduralOverlay

            if !style.isLight {
                LinearGradient(
                    colors: [
                        .black.opacity(0.28),
                        .black.opacity(0.18),
                        .black.opacity(0.54)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private var artworkOpacity: Double {
        switch style {
        case .classicFlow: 0.68
        case .stageLight: 0.28
        case .auroraWave: 0.25
        case .stardust: 0.35
        case .neonGlow: 0.22
        case .galleryPaper: 0.12
        }
    }

    @ViewBuilder
    private var baseGradient: some View {
        switch style {
        case .classicFlow:
            LinearGradient(
                colors: [
                    Color(red: 0.07, green: 0.08, blue: 0.13),
                    Color(red: 0.11, green: 0.10, blue: 0.18),
                    Color(red: 0.05, green: 0.05, blue: 0.09)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .stageLight:
            LinearGradient(
                colors: [
                    Color(red: 0.20, green: 0.04, blue: 0.05),
                    Color(red: 0.09, green: 0.03, blue: 0.04),
                    Color(red: 0.03, green: 0.02, blue: 0.03)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        case .auroraWave:
            LinearGradient(
                colors: [
                    Color(red: 0.03, green: 0.07, blue: 0.14),
                    Color(red: 0.04, green: 0.14, blue: 0.20),
                    Color(red: 0.08, green: 0.05, blue: 0.18)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .stardust:
            LinearGradient(
                colors: [
                    Color(red: 0.11, green: 0.07, blue: 0.12),
                    Color(red: 0.16, green: 0.09, blue: 0.11),
                    Color(red: 0.05, green: 0.04, blue: 0.07)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .neonGlow:
            LinearGradient(
                colors: [
                    Color(red: 0.05, green: 0.02, blue: 0.10),
                    Color(red: 0.11, green: 0.03, blue: 0.16),
                    Color(red: 0.03, green: 0.02, blue: 0.06)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        case .galleryPaper:
            LinearGradient(
                colors: [
                    Color(red: 0.97, green: 0.96, blue: 0.94),
                    Color(red: 0.93, green: 0.92, blue: 0.89)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    @ViewBuilder
    private var proceduralOverlay: some View {
        switch style {
        case .stageLight:
            TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !isPlaying)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                Canvas { ctx, canvasSize in
                    let beams: [(originX: CGFloat, angle: Double, width: CGFloat, opacity: Double)] = [
                        (0.22, sin(t * 0.45) * 0.22 + 0.18, 170, 0.22),
                        (0.52, cos(t * 0.38) * 0.20 - 0.05, 220, 0.18),
                        (0.80, sin(t * 0.52 + 1.4) * 0.22 - 0.24, 160, 0.20)
                    ]
                    for beam in beams {
                        let start = CGPoint(x: canvasSize.width * beam.originX, y: -40)
                        let endX = start.x + sin(beam.angle) * canvasSize.height * 1.2
                        var path = Path()
                        path.move(to: CGPoint(x: start.x - 16, y: start.y))
                        path.addLine(to: CGPoint(x: start.x + 16, y: start.y))
                        path.addLine(to: CGPoint(x: endX + beam.width, y: canvasSize.height + 40))
                        path.addLine(to: CGPoint(x: endX - beam.width, y: canvasSize.height + 40))
                        path.closeSubpath()

                        ctx.fill(
                            path,
                            with: .linearGradient(
                                Gradient(colors: [
                                    Color(red: 1.0, green: 0.45, blue: 0.35).opacity(beam.opacity),
                                    Color(red: 1.0, green: 0.30, blue: 0.25).opacity(0.02)
                                ]),
                                startPoint: start,
                                endPoint: CGPoint(x: endX, y: canvasSize.height)
                            )
                        )
                    }
                }
                .blur(radius: 24)
            }

        case .auroraWave:
            TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !isPlaying)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                Canvas { ctx, canvasSize in
                    let ribbonColors: [Color] = [
                        Color(red: 0.20, green: 0.90, blue: 0.78).opacity(0.22),
                        Color(red: 0.48, green: 0.36, blue: 0.96).opacity(0.18)
                    ]
                    for (idx, color) in ribbonColors.enumerated() {
                        let phase = Double(idx) * 2.1 + t * 0.35
                        var path = Path()
                        let baseY = canvasSize.height * (0.35 + Double(idx) * 0.18)
                        path.move(to: CGPoint(x: 0, y: baseY))
                        for x in stride(from: 0, through: canvasSize.width, by: 24) {
                            let rel = x / max(canvasSize.width, 1)
                            let y = baseY + sin(rel * .pi * 2.5 + phase) * 55
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                        path.addLine(to: CGPoint(x: canvasSize.width, y: canvasSize.height))
                        path.addLine(to: CGPoint(x: 0, y: canvasSize.height))
                        path.closeSubpath()
                        ctx.fill(path, with: .color(color))
                    }
                }
                .blur(radius: 56)
            }

        case .stardust:
            TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !isPlaying)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                Canvas { ctx, canvasSize in
                    for i in 0..<32 {
                        let seed = Double(i) * 1.37
                        let xFrac = (sin(seed * 3.1 + t * 0.08) * 0.5 + 0.5)
                        let yRaw = (seed * 0.29 - t * (0.015 + Double(i % 5) * 0.004)).truncatingRemainder(dividingBy: 1.0)
                        let yFrac = yRaw < 0 ? yRaw + 1.0 : yRaw
                        let radius = CGFloat(2 + (i % 5) * 2)
                        let rect = CGRect(
                            x: xFrac * canvasSize.width,
                            y: yFrac * canvasSize.height,
                            width: radius,
                            height: radius
                        )
                        ctx.fill(
                            Path(ellipseIn: rect),
                            with: .color(Color(red: 1.0, green: 0.84, blue: 0.60).opacity(0.12 + Double(i % 4) * 0.06))
                        )
                    }
                }
                .blur(radius: 1.5)
            }

        case .neonGlow:
            ZStack {
                RadialGradient(
                    colors: [Color(red: 0.85, green: 0.20, blue: 0.90).opacity(0.28), .clear],
                    center: .topTrailing,
                    startRadius: 20,
                    endRadius: max(size.width, size.height) * 0.6
                )
                RadialGradient(
                    colors: [Color(red: 0.15, green: 0.78, blue: 0.95).opacity(0.22), .clear],
                    center: .bottomLeading,
                    startRadius: 20,
                    endRadius: max(size.width, size.height) * 0.6
                )
            }

        case .classicFlow, .galleryPaper:
            EmptyView()
        }
    }
}

// MARK: - Player Mode Picker Popover (Layout + Stage Style)

private struct PlayerModePopover: View {
    @Binding var layoutMode: ImmersiveLayoutMode
    @Binding var visualStyle: ImmersiveVisualStyle

    private let styleColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Layout Mode Selector
            VStack(alignment: .leading, spacing: 8) {
                Text("布局模式")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    ForEach(ImmersiveLayoutMode.allCases) { mode in
                        let isSelected = (mode == layoutMode)
                        Button {
                            layoutMode = mode
                        } label: {
                            VStack(spacing: 6) {
                                layoutWireframe(mode, isSelected: isSelected)
                                    .frame(height: 40)
                                    .frame(maxWidth: .infinity)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.05))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isSelected ? 1.5 : 0.5)
                                    )

                                HStack(spacing: 4) {
                                    Image(systemName: isSelected ? "record.circle.fill" : "circle")
                                        .font(.caption2)
                                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                                    Text(mode.rawValue)
                                        .font(.caption)
                                        .fontWeight(isSelected ? .semibold : .regular)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            // Visual Stage Style Grid
            VStack(alignment: .leading, spacing: 8) {
                Text("舞台动效与风格")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: styleColumns, spacing: 10) {
                    ForEach(ImmersiveVisualStyle.allCases) { item in
                        let isSelected = (item == visualStyle)
                        Button {
                            visualStyle = item
                        } label: {
                            VStack(spacing: 5) {
                                ZStack(alignment: .bottomTrailing) {
                                    stylePreviewCard(item)
                                        .frame(height: 62)
                                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: isSelected ? 2 : 0.6)
                                        )

                                    if isSelected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.caption)
                                            .foregroundStyle(.white, Color.accentColor)
                                            .padding(5)
                                    }
                                }

                                Text(item.rawValue)
                                    .font(.caption)
                                    .fontWeight(isSelected ? .semibold : .regular)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 310)
    }

    @ViewBuilder
    private func layoutWireframe(_ mode: ImmersiveLayoutMode, isSelected: Bool) -> some View {
        let fg = isSelected ? Color.accentColor : Color.secondary.opacity(0.7)
        switch mode {
        case .standard:
            HStack(spacing: 6) {
                Circle().fill(fg).frame(width: 14, height: 14)
                VStack(alignment: .leading, spacing: 3) {
                    Capsule().fill(fg).frame(width: 18, height: 2.5)
                    Capsule().fill(fg.opacity(0.6)).frame(width: 14, height: 2.5)
                    Capsule().fill(fg.opacity(0.4)).frame(width: 16, height: 2.5)
                }
            }
        case .vinyl:
            ZStack {
                Circle().strokeBorder(fg, lineWidth: 2).frame(width: 22, height: 22)
                Circle().fill(fg).frame(width: 6, height: 6)
            }
        case .lyricsFocus:
            VStack(spacing: 3) {
                Capsule().fill(fg.opacity(0.45)).frame(width: 22, height: 2.5)
                Capsule().fill(fg).frame(width: 30, height: 3)
                Capsule().fill(fg.opacity(0.45)).frame(width: 20, height: 2.5)
            }
        }
    }

    @ViewBuilder
    private func stylePreviewCard(_ item: ImmersiveVisualStyle) -> some View {
        ZStack {
            switch item {
            case .classicFlow:
                LinearGradient(
                    colors: [Color(red: 0.14, green: 0.22, blue: 0.34), Color(red: 0.06, green: 0.10, blue: 0.16)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .stageLight:
                LinearGradient(
                    colors: [Color(red: 0.55, green: 0.12, blue: 0.12), Color(red: 0.14, green: 0.04, blue: 0.05)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            case .auroraWave:
                LinearGradient(
                    colors: [Color(red: 0.05, green: 0.28, blue: 0.32), Color(red: 0.14, green: 0.10, blue: 0.32)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .stardust:
                LinearGradient(
                    colors: [Color(red: 0.24, green: 0.14, blue: 0.20), Color(red: 0.08, green: 0.06, blue: 0.10)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .neonGlow:
                LinearGradient(
                    colors: [Color(red: 0.16, green: 0.04, blue: 0.26), Color(red: 0.05, green: 0.02, blue: 0.10)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            case .galleryPaper:
                LinearGradient(
                    colors: [Color(red: 0.96, green: 0.95, blue: 0.93), Color(red: 0.89, green: 0.88, blue: 0.85)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }

            VStack(spacing: 3) {
                Text("让旋律停留在")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(item.activeLyricText)
                    .shadow(color: item.lyricGlowColor, radius: 4)
                Text("此刻的光影之中")
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .foregroundStyle(item.inactiveLyricText)
            }
        }
    }
}
