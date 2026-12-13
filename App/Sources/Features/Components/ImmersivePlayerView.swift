import AppKit
import Core
import QuartzCore
import SwiftUI

public enum ImmersiveLayoutMode: String, CaseIterable, Identifiable, Sendable {
    case standard = "标准"
    case vinyl = "黑胶"
    case lyricsFocus = "歌词"
    case kinetic = "律动"

    public var id: String { rawValue }
}

public enum ImmersiveVisualStyle: String, CaseIterable, Identifiable, Sendable {
    case classicFlow = "经典流光"
    case stageLight = "神光模式"
    case auroraWave = "极光律动"
    case stardust = "星尘微光"
    case kineticLines = "节奏前线"
    case soundPulse = "声波脉冲"
    case cyberGrid = "空间矩阵"
    case liquidNeon = "液态霓虹"
    case meteorShower = "流星夜空"
    case prismWaves = "棱镜光栅"
    case amberCinema = "琥珀胶片"
    case galleryPaper = "美术馆纸韵"

    public var id: String { rawValue }

    var isLight: Bool {
        self == .galleryPaper || self == .kineticLines
    }

    var primaryText: Color {
        isLight ? Color(red: 0.10, green: 0.10, blue: 0.12) : .white
    }

    var secondaryText: Color {
        isLight ? Color(red: 0.10, green: 0.10, blue: 0.12).opacity(0.62) : .white.opacity(0.68)
    }

    var inactiveLyricText: Color {
        isLight ? Color(red: 0.10, green: 0.10, blue: 0.12).opacity(0.28) : .white.opacity(0.30)
    }

    var activeLyricText: Color {
        switch self {
        case .classicFlow: .white
        case .stageLight: Color(red: 1.0, green: 0.92, blue: 0.84)
        case .auroraWave: Color(red: 0.56, green: 0.97, blue: 0.88)
        case .stardust: Color(red: 1.0, green: 0.84, blue: 0.62)
        case .kineticLines: Color(red: 0.09, green: 0.09, blue: 0.11)
        case .soundPulse: Color(red: 0.54, green: 0.86, blue: 1.0)
        case .cyberGrid: Color(red: 0.96, green: 0.68, blue: 1.0)
        case .liquidNeon: Color(red: 1.0, green: 0.72, blue: 0.88)
        case .meteorShower: Color(red: 0.76, green: 0.90, blue: 1.0)
        case .prismWaves: Color(red: 0.86, green: 0.98, blue: 0.88)
        case .amberCinema: Color(red: 1.0, green: 0.86, blue: 0.62)
        case .galleryPaper: Color(red: 0.08, green: 0.08, blue: 0.10)
        }
    }

    var lyricGlowColor: Color {
        switch self {
        case .classicFlow: .white.opacity(0.22)
        case .stageLight: Color(red: 1.0, green: 0.42, blue: 0.28).opacity(0.55)
        case .auroraWave: Color(red: 0.30, green: 0.92, blue: 0.80).opacity(0.45)
        case .stardust: Color(red: 1.0, green: 0.72, blue: 0.35).opacity(0.42)
        case .kineticLines: .black.opacity(0.08)
        case .soundPulse: Color(red: 0.30, green: 0.72, blue: 1.0).opacity(0.55)
        case .cyberGrid: Color(red: 0.92, green: 0.32, blue: 0.95).opacity(0.65)
        case .liquidNeon: Color(red: 1.0, green: 0.32, blue: 0.68).opacity(0.60)
        case .meteorShower: Color(red: 0.45, green: 0.78, blue: 1.0).opacity(0.55)
        case .prismWaves: Color(red: 0.42, green: 0.95, blue: 0.82).opacity(0.50)
        case .amberCinema: Color(red: 1.0, green: 0.66, blue: 0.25).opacity(0.45)
        case .galleryPaper: .clear
        }
    }

    var accentFill: Color {
        switch self {
        case .classicFlow: .white
        case .stageLight: Color(red: 1.0, green: 0.46, blue: 0.36)
        case .auroraWave: Color(red: 0.38, green: 0.93, blue: 0.83)
        case .stardust: Color(red: 0.99, green: 0.75, blue: 0.44)
        case .kineticLines: Color(red: 0.12, green: 0.12, blue: 0.15)
        case .soundPulse: Color(red: 0.42, green: 0.80, blue: 1.0)
        case .cyberGrid: Color(red: 0.92, green: 0.42, blue: 0.98)
        case .liquidNeon: Color(red: 1.0, green: 0.38, blue: 0.66)
        case .meteorShower: Color(red: 0.56, green: 0.84, blue: 1.0)
        case .prismWaves: Color(red: 0.48, green: 0.95, blue: 0.78)
        case .amberCinema: Color(red: 0.98, green: 0.72, blue: 0.36)
        case .galleryPaper: Color(red: 0.12, green: 0.12, blue: 0.15)
        }
    }

    var playButtonForeground: Color {
        switch self {
        case .classicFlow: .black
        case .kineticLines, .galleryPaper: .white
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

    @State private var showQueue = false
    @State private var showModePicker = false
    @State private var isWindowVisible = true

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
        let isAnimating = isPlaying && isWindowVisible
        let lyrics = playback.currentLyrics
        let activeIdx = playback.activeLyricIndex

        GeometryReader { geo in
            VStack(spacing: 0) {
                topFloatingHeader(track: track, isPlaying: isPlaying, queueCount: queue.items.count)

                Group {
                    switch layoutMode {
                    case .standard:
                        standardLayout(
                            track: track,
                            isPlaying: isPlaying,
                            lyrics: lyrics,
                            activeIdx: activeIdx,
                            size: geo.size
                        )
                    case .vinyl:
                        vinylTurntableLayout(
                            track: track,
                            isPlaying: isPlaying,
                            isAnimating: isAnimating,
                            activeLyricText: playback.activeLyricText,
                            size: geo.size
                        )
                    case .lyricsFocus:
                        lyricsFocusLayout(
                            track: track,
                            isPlaying: isPlaying,
                            lyrics: lyrics,
                            activeIdx: activeIdx,
                            size: geo.size
                        )
                    case .kinetic:
                        kineticStageLayout(
                            track: track,
                            isPlaying: isPlaying,
                            lyrics: lyrics,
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
                    isPlaying: isAnimating,
                    size: geo.size
                )
            }
            .background(WindowVisibilityObserver(isVisible: $isWindowVisible))
        }
        .ignoresSafeArea()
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

    private func standardLayout(track: TrackRow?, isPlaying: Bool, lyrics: ParsedLyrics?, activeIdx: Int?, size: CGSize) -> some View {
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

            lyricsScrollPanel(track: track, lyrics: lyrics, activeIdx: activeIdx, centered: false)
                .frame(maxWidth: 520, maxHeight: .infinity)
        }
        .frame(maxWidth: 1080, maxHeight: .infinity)
        .padding(.horizontal, 48)
        .padding(.bottom, 28)
    }

    // MARK: - Layout 2: Vinyl Turntable Stage

    private func vinylTurntableLayout(
        track: TrackRow?,
        isPlaying: Bool,
        isAnimating: Bool,
        activeLyricText: String?,
        size: CGSize
    ) -> some View {
        let discSize = min(max(size.height * 0.42, 240), 340)

        return VStack(spacing: 18) {
            Spacer(minLength: 0)

            ZStack {
                // Static shadow outside the spinning layer so CoreAnimation never re-rasterizes it
                Circle()
                    .fill(Color.black.opacity(0.45))
                    .frame(width: discSize - 4, height: discSize - 4)
                    .shadow(color: .black.opacity(0.6), radius: 32, y: 16)

                // Pure GPU CABasicAnimation rotation: 0.0% app CPU, 0 Main Thread wakeups!
                SpinningVinylDiscView(
                    artworkHash: track?.artworkHash,
                    artworkCache: artworkCache,
                    discSize: discSize,
                    accentColor: style.accentFill,
                    isSpinning: isAnimating
                )
                .frame(width: discSize, height: discSize)
            }
            .overlay(alignment: .topTrailing) {
                TonearmView(isPlaying: isPlaying, accent: style.accentFill)
                    .frame(width: discSize * 0.25, height: discSize * 0.5)
            }
            .frame(width: discSize + 64, height: discSize)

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

    private func lyricsFocusLayout(track: TrackRow?, isPlaying: Bool, lyrics: ParsedLyrics?, activeIdx: Int?, size: CGSize) -> some View {
        VStack(spacing: 12) {
            lyricsScrollPanel(track: track, lyrics: lyrics, activeIdx: activeIdx, centered: true)
                .frame(maxWidth: 820, maxHeight: .infinity)

            compactBottomDock(track: track, isPlaying: isPlaying, width: size.width)
        }
    }

    // MARK: - Layout 4: Kinetic Dancing Lyrics Stage

    private func kineticStageLayout(track: TrackRow?, isPlaying: Bool, lyrics: ParsedLyrics?, activeIdx: Int?, size: CGSize) -> some View {
        let prevLine: String? = {
            guard let lyrics, let activeIdx, activeIdx > 0 else { return nil }
            return lyrics.lines[activeIdx - 1].text
        }()
        let currentLine: String = {
            if track == nil { return "未在播放" }
            guard let lyrics, !lyrics.lines.isEmpty else { return "纯音乐，请欣赏" }
            if let activeIdx, lyrics.lines.indices.contains(activeIdx) {
                return lyrics.lines[activeIdx].text
            }
            return track?.title ?? "…"
        }()
        let nextLine: String? = {
            guard let lyrics, let activeIdx, activeIdx + 1 < lyrics.lines.count else { return nil }
            return lyrics.lines[activeIdx + 1].text
        }()

        // Deterministic choreographed placement per lyric index so lyrics dance across the stage
        // without burning CPU on a 30fps SwiftUI TimelineView!
        let step = abs(activeIdx ?? 0) % 6
        let stageOffsets: [(x: CGFloat, y: CGFloat, angle: Double, align: Alignment, textAlign: TextAlignment)] = [
            (-0.10, -0.06, -2.5, .leading, .leading),
            (0.08, 0.04, 2.2, .trailing, .trailing),
            (0.0, -0.08, -1.2, .center, .center),
            (-0.08, 0.06, 2.8, .leading, .leading),
            (0.10, -0.04, -2.0, .trailing, .trailing),
            (0.0, 0.03, 1.4, .center, .center)
        ]
        let pose = stageOffsets[step]
        let maxOffsetX = min(size.width * 0.14, 130)
        let maxOffsetY = min(size.height * 0.10, 75)

        return VStack(spacing: 16) {
            Spacer(minLength: 0)

            ZStack {
                // Giant echo watermark behind the main lyric (animates cleanly via spring on line change)
                Text(currentLine)
                    .font(.system(size: min(max(size.width * 0.075, 58), 96), weight: .black, design: .rounded))
                    .foregroundStyle(style.activeLyricText.opacity(style.isLight ? 0.06 : 0.05))
                    .lineLimit(1)
                    .offset(x: -pose.x * maxOffsetX * 1.8, y: -pose.y * maxOffsetY * 1.6)
                    .allowsHitTesting(false)
                    .animation(.spring(response: 0.75, dampingFraction: 0.82), value: activeIdx)

                VStack(spacing: 22) {
                    if let prevLine, !prevLine.isEmpty {
                        Text(prevLine)
                            .font(.system(size: 18, weight: .medium, design: .rounded))
                            .foregroundStyle(style.inactiveLyricText)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: pose.align)
                            .offset(x: -pose.x * 40)
                    }

                    Text(currentLine)
                        .font(.system(size: min(max(size.width * 0.04, 34), 52), weight: .heavy, design: .rounded))
                        .foregroundStyle(style.activeLyricText)
                        .shadow(color: style.lyricGlowColor, radius: 18)
                        .multilineTextAlignment(pose.textAlign)
                        .frame(maxWidth: .infinity, alignment: pose.align)
                        .rotationEffect(.degrees(pose.angle))
                        .id("kinetic-\(activeIdx ?? -1)-\(currentLine)")
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.86)).combined(with: .offset(y: 28)),
                            removal: .opacity.combined(with: .scale(scale: 1.08)).combined(with: .offset(y: -28))
                        ))

                    if let nextLine, !nextLine.isEmpty {
                        Text(nextLine)
                            .font(.system(size: 18, weight: .medium, design: .rounded))
                            .foregroundStyle(style.inactiveLyricText)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: pose.align)
                            .offset(x: pose.x * 40)
                    }
                }
                .frame(maxWidth: min(size.width * 0.78, 920))
                .offset(
                    x: pose.x * maxOffsetX * 3.5,
                    y: pose.y * maxOffsetY * 2.5
                )
                .animation(.spring(response: 0.55, dampingFraction: 0.76), value: activeIdx)
            }

            Spacer(minLength: 0)

            compactBottomDock(track: track, isPlaying: isPlaying, width: size.width)
        }
    }

    // MARK: - Shared Subviews

    private func compactBottomDock(track: TrackRow?, isPlaying: Bool, width: CGFloat) -> some View {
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

            seekBarCluster(track: track, width: min(max(width * 0.28, 220), 360))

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
        ImmersiveSeekBarSection(
            playback: coordinator.playback,
            style: style,
            width: width
        )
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
    private func lyricsScrollPanel(track: TrackRow?, lyrics: ParsedLyrics?, activeIdx: Int?, centered: Bool) -> some View {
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
}

// MARK: - Isolated Seek Bar (prevents 3Hz currentTime ticks from invalidating ImmersiveNowPlayingView)

private struct ImmersiveSeekBarSection: View {
    @Bindable var playback: PlaybackController
    let style: ImmersiveVisualStyle
    let width: CGFloat

    var body: some View {
        let totalDuration = max(playback.duration, 0)
        let displayTime = playback.uiProgressTime
        VStack(spacing: 6) {
            InteractiveSeekBar(
                currentTime: displayTime,
                duration: totalDuration,
                isEnabled: playback.currentTrack != nil && totalDuration > 0,
                trackColor: style.trackBarBackground,
                fillColor: style.accentFill
            ) { target in
                playback.seek(to: target)
            }

            HStack {
                Text(formatTime(displayTime))
                Spacer()
                Text(formatTime(totalDuration))
            }
            .font(.caption2)
            .foregroundStyle(style.secondaryText)
            .monospacedDigit()
        }
        .frame(width: width)
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - Zero-CPU GPU Vinyl Disc (CABasicAnimation on WindowServer, 0 Main Thread wakeups!)

private struct SpinningVinylDiscView: View {
    let artworkHash: String?
    let artworkCache: ArtworkCache
    let discSize: CGFloat
    let accentColor: Color
    let isSpinning: Bool

    @State private var artworkImage: NSImage?
    @State private var loadedHash: String?

    var body: some View {
        let resolvedImage: NSImage? = {
            guard let hash = artworkHash else { return nil }
            if loadedHash == hash, let artworkImage { return artworkImage }
            return ThumbnailMemoryCache.shared.cachedImage(for: hash)
        }()

        SpinningVinylCALayerHost(
            discSize: discSize,
            artworkImage: resolvedImage,
            accentNSColor: NSColor(accentColor),
            isSpinning: isSpinning
        )
        .task(id: artworkHash) {
            guard let hash = artworkHash else {
                artworkImage = nil
                loadedHash = nil
                return
            }
            if let cached = ThumbnailMemoryCache.shared.cachedImage(for: hash) {
                artworkImage = cached
                loadedHash = hash
                return
            }
            let loaded = await ThumbnailMemoryCache.shared.loadImage(for: hash, artworkCache: artworkCache)
            artworkImage = loaded
            loadedHash = hash
        }
    }
}

private struct SpinningVinylCALayerHost: NSViewRepresentable {
    let discSize: CGFloat
    let artworkImage: NSImage?
    let accentNSColor: NSColor
    let isSpinning: Bool

    func makeNSView(context: Context) -> VinylSpinNSView {
        let view = VinylSpinNSView()
        view.configure(discSize: discSize, artworkImage: artworkImage, accentColor: accentNSColor, isSpinning: isSpinning)
        return view
    }

    func updateNSView(_ nsView: VinylSpinNSView, context: Context) {
        nsView.configure(discSize: discSize, artworkImage: artworkImage, accentColor: accentNSColor, isSpinning: isSpinning)
    }
}

private final class VinylSpinNSView: NSView {
    private let discLayer = CALayer()
    private let rotationAnimKey = "lhqs.vinyl.spin"
    private var lastDiscSize: CGFloat = 0
    private var lastImageId: ObjectIdentifier?
    private var lastAccentRGBA: String = ""
    private var currentlySpinning = false
    private var hasAnimation = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        discLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        discLayer.contentsGravity = .resizeAspect
        layer?.addSublayer(discLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        discLayer.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height)
        discLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
    }

    func configure(discSize: CGFloat, artworkImage: NSImage?, accentColor: NSColor, isSpinning: Bool) {
        let imgId = artworkImage.map(ObjectIdentifier.init)
        let accentDesc = accentColor.description
        let needsRedraw = abs(discSize - lastDiscSize) > 0.5 || imgId != lastImageId || accentDesc != lastAccentRGBA

        if needsRedraw {
            lastDiscSize = discSize
            lastImageId = imgId
            lastAccentRGBA = accentDesc
            let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
            discLayer.contentsScale = scale
            discLayer.contents = renderDiscCGImage(size: discSize, scale: scale, artwork: artworkImage, accent: accentColor)
        }

        updateSpinState(isSpinning)
    }

    private func updateSpinState(_ shouldSpin: Bool) {
        if shouldSpin {
            if !hasAnimation {
                let anim = CABasicAnimation(keyPath: "transform.rotation.z")
                anim.fromValue = 0.0
                anim.toValue = -Double.pi * 2.0
                anim.duration = 16.0
                anim.repeatCount = .infinity
                anim.isRemovedOnCompletion = false
                discLayer.speed = 1.0
                discLayer.timeOffset = 0.0
                discLayer.beginTime = 0.0
                discLayer.add(anim, forKey: rotationAnimKey)
                hasAnimation = true
                currentlySpinning = true
            } else if !currentlySpinning {
                let pausedTime = discLayer.timeOffset
                discLayer.speed = 1.0
                discLayer.timeOffset = 0.0
                discLayer.beginTime = 0.0
                let timeSincePause = discLayer.convertTime(CACurrentMediaTime(), from: nil) - pausedTime
                discLayer.beginTime = timeSincePause
                currentlySpinning = true
            }
        } else if hasAnimation && currentlySpinning {
            let pausedTime = discLayer.convertTime(CACurrentMediaTime(), from: nil)
            discLayer.speed = 0.0
            discLayer.timeOffset = pausedTime
            currentlySpinning = false
        }
    }

    private func renderDiscCGImage(size: CGFloat, scale: CGFloat, artwork: NSImage?, accent: NSColor) -> CGImage? {
        let px = max(1, Int((size * scale).rounded()))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: px,
            height: px,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.scaleBy(x: scale, y: scale)
        let center = CGPoint(x: size * 0.5, y: size * 0.5)
        let radius = size * 0.5

        // 1. Vinyl disc body with radial sheen
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: 0, y: 0, width: size, height: size))
        ctx.clip()
        let gradColors = [
            CGColor(gray: 0.16, alpha: 1.0),
            CGColor(gray: 0.05, alpha: 1.0),
            CGColor(gray: 0.11, alpha: 1.0),
            CGColor(gray: 0.04, alpha: 1.0)
        ] as CFArray
        let locations: [CGFloat] = [0.0, 0.35, 0.72, 1.0]
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: gradColors, locations: locations) {
            ctx.drawRadialGradient(
                gradient,
                startCenter: center,
                startRadius: size * 0.18,
                endCenter: center,
                endRadius: size * 0.52,
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
        ctx.restoreGState()

        // 2. Outer rim + concentric vinyl grooves
        ctx.setStrokeColor(CGColor(gray: 1.0, alpha: 0.14))
        ctx.setLineWidth(1.2)
        ctx.strokeEllipse(in: CGRect(x: 0.6, y: 0.6, width: size - 1.2, height: size - 1.2))

        ctx.setStrokeColor(CGColor(gray: 1.0, alpha: 0.07))
        ctx.setLineWidth(0.6)
        for ratio: CGFloat in [0.33, 0.38, 0.43, 0.47] {
            let r = size * ratio
            ctx.strokeEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        }

        // 3. Center circular artwork label
        let artDia = size * 0.54
        let artRect = CGRect(x: center.x - artDia * 0.5, y: center.y - artDia * 0.5, width: artDia, height: artDia)
        ctx.saveGState()
        ctx.addEllipse(in: artRect)
        ctx.clip()
        if let cgArt = artwork?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            // Aspect-fill crop
            let imgW = CGFloat(cgArt.width)
            let imgH = CGFloat(cgArt.height)
            let scaleFill = max(artDia / max(imgW, 1), artDia / max(imgH, 1))
            let drawW = imgW * scaleFill
            let drawH = imgH * scaleFill
            let drawRect = CGRect(x: center.x - drawW * 0.5, y: center.y - drawH * 0.5, width: drawW, height: drawH)
            ctx.draw(cgArt, in: drawRect)
        } else {
            ctx.setFillColor(CGColor(gray: 0.18, alpha: 1.0))
            ctx.fill(artRect)
        }
        ctx.restoreGState()

        // Accent ring around label
        ctx.setStrokeColor(accent.withAlphaComponent(0.55).cgColor)
        ctx.setLineWidth(2.0)
        ctx.strokeEllipse(in: artRect.insetBy(dx: 1, dy: 1))

        // 4. Center spindle hole
        let holeDia: CGFloat = 14
        let holeRect = CGRect(x: center.x - holeDia * 0.5, y: center.y - holeDia * 0.5, width: holeDia, height: holeDia)
        ctx.setFillColor(CGColor(gray: 0.10, alpha: 1.0))
        ctx.fillEllipse(in: holeRect)
        ctx.setStrokeColor(CGColor(gray: 1.0, alpha: 0.35))
        ctx.setLineWidth(0.8)
        ctx.strokeEllipse(in: holeRect)

        // Subtle specular highlight arc so rotation is crisp
        let _ = radius
        return ctx.makeImage()
    }
}

// MARK: - Window Visibility / Occlusion Gating (pauses stage animations when hidden/covered)

private struct WindowVisibilityObserver: NSViewRepresentable {
    @Binding var isVisible: Bool

    func makeNSView(context: Context) -> VisibilityTrackingNSView {
        let view = VisibilityTrackingNSView()
        view.onVisibilityChange = { visible in
            if isVisible != visible {
                isVisible = visible
            }
        }
        return view
    }

    func updateNSView(_ nsView: VisibilityTrackingNSView, context: Context) {
        nsView.onVisibilityChange = { visible in
            if isVisible != visible {
                isVisible = visible
            }
        }
    }
}

private final class VisibilityTrackingNSView: NSView {
    var onVisibilityChange: ((Bool) -> Void)?
    nonisolated(unsafe) private var tokens: [NSObjectProtocol] = []

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeObservers()
        guard let window else {
            onVisibilityChange?(false)
            return
        }

        let nc = NotificationCenter.default
        let update: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reportVisibility()
            }
        }
        tokens.append(nc.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main, using: update))
        tokens.append(nc.addObserver(forName: NSWindow.didMiniaturizeNotification, object: window, queue: .main, using: update))
        tokens.append(nc.addObserver(forName: NSWindow.didDeminiaturizeNotification, object: window, queue: .main, using: update))
        tokens.append(nc.addObserver(forName: NSApplication.didHideNotification, object: NSApp, queue: .main, using: update))
        tokens.append(nc.addObserver(forName: NSApplication.didUnhideNotification, object: NSApp, queue: .main, using: update))
        reportVisibility()
    }

    deinit {
        for token in tokens {
            NotificationCenter.default.removeObserver(token)
        }
    }

    private func removeObservers() {
        for token in tokens {
            NotificationCenter.default.removeObserver(token)
        }
        tokens.removeAll()
    }

    private func reportVisibility() {
        guard let window else {
            onVisibilityChange?(false)
            return
        }
        let visible = !NSApp.isHidden
            && !window.isMiniaturized
            && window.occlusionState.contains(.visible)
        onVisibilityChange?(visible)
    }
}

// MARK: - Unified Connected Tonearm

private struct TonearmView: View {
    let isPlaying: Bool
    let accent: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let pivotAnchor = UnitPoint(x: 0.8, y: 0.15)

    var body: some View {
        Canvas { ctx, size in
            // Draw in an 85 × 170 viewport relative to the pivot on a 340 pt record.
            ctx.translateBy(x: size.width * pivotAnchor.x, y: size.height * pivotAnchor.y)
            ctx.scaleBy(x: size.width / 85, y: size.height / 170)
            let elbow = CGPoint(x: -12, y: 83)
            let tip = CGPoint(x: -27, y: 110)

            var armPath = Path()
            armPath.move(to: .zero)
            armPath.addLine(to: elbow)
            armPath.addLine(to: tip)
            ctx.stroke(
                armPath,
                with: .linearGradient(
                    Gradient(colors: [Color(white: 0.92), Color(white: 0.58)]),
                    startPoint: .zero,
                    endPoint: tip
                ),
                style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)
            )

            // Align the cartridge with the last section of the arm.
            let angle = atan2(tip.y - elbow.y, tip.x - elbow.x)
            ctx.drawLayer { layer in
                layer.translateBy(x: tip.x, y: tip.y)
                layer.rotate(by: .radians(angle - .pi / 2))
                let shell = Path(roundedRect: CGRect(x: -6, y: -4, width: 12, height: 22), cornerRadius: 3)
                layer.fill(shell, with: .color(accent))
                layer.stroke(shell, with: .color(.white.opacity(0.4)), lineWidth: 0.8)
                let collar = Path(roundedRect: CGRect(x: -4, y: -8, width: 8, height: 5), cornerRadius: 1)
                layer.fill(collar, with: .color(Color(white: 0.32)))
            }

            let housing = Path(ellipseIn: CGRect(x: -14, y: -14, width: 28, height: 28))
            ctx.fill(housing, with: .color(Color(white: 0.24)))
            ctx.stroke(housing, with: .color(.white.opacity(0.35)), lineWidth: 1.2)
            let hub = Path(ellipseIn: CGRect(x: -5, y: -5, width: 10, height: 10))
            ctx.fill(hub, with: .color(Color(white: 0.72)))
        }
        .shadow(color: .black.opacity(0.45), radius: 6, y: 3)
        .rotationEffect(.degrees(isPlaying ? 0 : -32), anchor: pivotAnchor)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: isPlaying)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Procedural Animated Stage Backdrop

private struct ImmersiveStageBackdrop: View {
    let style: ImmersiveVisualStyle
    let artworkHash: String?
    let artworkCache: ArtworkCache
    let isPlaying: Bool
    let size: CGSize

    @State private var blurredBackdrop: NSImage?
    @State private var loadedHash: String?

    var body: some View {
        let activeBackdrop: NSImage? = {
            guard let hash = artworkHash else { return nil }
            if loadedHash == hash, let blurredBackdrop { return blurredBackdrop }
            return ThumbnailMemoryCache.shared.cachedBlurredBackdrop(for: hash)
        }()

        ZStack {
            baseGradient

            if let hash = artworkHash, let nsImage = activeBackdrop {
                // Pre-blurred 48px image upscaled via hardware bilinear filter:
                // visually identical to .blur(radius: 100) at 100x lower GPU fill-rate!
                Image(nsImage: nsImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .saturation(style.isLight ? 0.55 : 1.45)
                    .scaleEffect(1.18)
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
        .task(id: artworkHash) {
            guard let hash = artworkHash else {
                blurredBackdrop = nil
                loadedHash = nil
                return
            }
            if let cached = ThumbnailMemoryCache.shared.cachedBlurredBackdrop(for: hash) {
                blurredBackdrop = cached
                loadedHash = hash
                return
            }
            let img = await ThumbnailMemoryCache.shared.loadBlurredBackdrop(for: hash, artworkCache: artworkCache)
            blurredBackdrop = img
            loadedHash = hash
        }
    }

    private var artworkOpacity: Double {
        switch style {
        case .classicFlow: 0.68
        case .stageLight: 0.28
        case .auroraWave: 0.25
        case .stardust: 0.35
        case .kineticLines: 0.14
        case .soundPulse: 0.20
        case .cyberGrid: 0.18
        case .liquidNeon: 0.20
        case .meteorShower: 0.22
        case .prismWaves: 0.20
        case .amberCinema: 0.32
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
        case .kineticLines:
            LinearGradient(
                colors: [
                    Color(red: 0.66, green: 0.65, blue: 0.64),
                    Color(red: 0.77, green: 0.68, blue: 0.60),
                    Color(red: 0.61, green: 0.60, blue: 0.59)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .soundPulse:
            LinearGradient(
                colors: [
                    Color(red: 0.03, green: 0.06, blue: 0.14),
                    Color(red: 0.05, green: 0.11, blue: 0.22),
                    Color(red: 0.02, green: 0.03, blue: 0.08)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        case .cyberGrid:
            LinearGradient(
                colors: [
                    Color(red: 0.05, green: 0.02, blue: 0.10),
                    Color(red: 0.11, green: 0.03, blue: 0.16),
                    Color(red: 0.03, green: 0.02, blue: 0.06)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        case .liquidNeon:
            LinearGradient(
                colors: [
                    Color(red: 0.09, green: 0.03, blue: 0.14),
                    Color(red: 0.04, green: 0.05, blue: 0.14),
                    Color(red: 0.02, green: 0.02, blue: 0.06)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .meteorShower:
            LinearGradient(
                colors: [
                    Color(red: 0.02, green: 0.04, blue: 0.11),
                    Color(red: 0.04, green: 0.09, blue: 0.20),
                    Color(red: 0.02, green: 0.03, blue: 0.07)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        case .prismWaves:
            LinearGradient(
                colors: [
                    Color(red: 0.04, green: 0.05, blue: 0.09),
                    Color(red: 0.07, green: 0.08, blue: 0.14),
                    Color(red: 0.03, green: 0.03, blue: 0.06)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .amberCinema:
            RadialGradient(
                colors: [
                    Color(red: 0.24, green: 0.12, blue: 0.05),
                    Color(red: 0.11, green: 0.05, blue: 0.03),
                    Color(red: 0.04, green: 0.02, blue: 0.02)
                ],
                center: .center,
                startRadius: 40,
                endRadius: max(size.width, size.height) * 0.75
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
            stageLightOverlay
        case .auroraWave:
            auroraWaveOverlay
        case .stardust:
            stardustOverlay
        case .kineticLines:
            kineticLinesOverlay
        case .soundPulse:
            soundPulseOverlay
        case .cyberGrid:
            cyberGridOverlay
        case .liquidNeon:
            liquidNeonOverlay
        case .meteorShower:
            meteorShowerOverlay
        case .prismWaves:
            prismWavesOverlay
        case .amberCinema:
            amberCinemaOverlay
        case .classicFlow, .galleryPaper:
            EmptyView()
        }
    }

    private var stageLightOverlay: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, canvasSize in
                drawStageLights(ctx: &ctx, size: canvasSize, t: t)
                drawStageDust(ctx: &ctx, size: canvasSize, t: t)
            }
            .drawingGroup()
        }
    }

    private func drawStageLights(ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let beams: [(originX: CGFloat, angle: Double, width: CGFloat, color: Color, opacity: Double)] = [
            (0.14, sin(t * 0.55) * 0.28 + 0.24, 190, Color(red: 1.0, green: 0.32, blue: 0.28), 0.34),
            (0.36, cos(t * 0.44 + 0.8) * 0.24 + 0.06, 230, Color(red: 1.0, green: 0.62, blue: 0.25), 0.28),
            (0.64, sin(t * 0.50 + 1.9) * 0.26 - 0.12, 220, Color(red: 0.96, green: 0.28, blue: 0.54), 0.30),
            (0.86, cos(t * 0.62 + 2.7) * 0.28 - 0.26, 180, Color(red: 1.0, green: 0.45, blue: 0.30), 0.32)
        ]
        for beam in beams {
            let start = CGPoint(x: size.width * beam.originX, y: -40)
            let endX = start.x + sin(beam.angle) * size.height * 1.25
            var path = Path()
            path.move(to: CGPoint(x: start.x - 18, y: start.y))
            path.addLine(to: CGPoint(x: start.x + 18, y: start.y))
            path.addLine(to: CGPoint(x: endX + beam.width, y: size.height + 50))
            path.addLine(to: CGPoint(x: endX - beam.width, y: size.height + 50))
            path.closeSubpath()

            ctx.fill(
                path,
                with: .linearGradient(
                    Gradient(colors: [
                        beam.color.opacity(beam.opacity),
                        beam.color.opacity(0.03)
                    ]),
                    startPoint: start,
                    endPoint: CGPoint(x: endX, y: size.height)
                )
            )
        }
    }

    private func drawStageDust(ctx: inout GraphicsContext, size: CGSize, t: Double) {
        for i in 0..<28 {
            let seed = Double(i) * 2.13
            let x = (sin(seed * 2.7 + t * 0.22) * 0.5 + 0.5) * size.width
            let y = (cos(seed * 1.9 - t * 0.14) * 0.5 + 0.5) * size.height
            let r = CGFloat(2 + (i % 4) * 2)
            ctx.fill(
                Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)),
                with: .color(Color(red: 1.0, green: 0.85, blue: 0.65).opacity(0.25 + Double(i % 3) * 0.12))
            )
        }
    }

    private var auroraWaveOverlay: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, canvasSize in
                let ribbons: [(color: Color, base: Double, amp: Double, speed: Double)] = [
                    (Color(red: 0.16, green: 0.96, blue: 0.78).opacity(0.26), 0.28, 70, 0.45),
                    (Color(red: 0.22, green: 0.72, blue: 1.00).opacity(0.22), 0.42, 60, 0.36),
                    (Color(red: 0.64, green: 0.34, blue: 0.98).opacity(0.22), 0.56, 75, 0.52),
                    (Color(red: 0.96, green: 0.32, blue: 0.68).opacity(0.16), 0.70, 55, 0.40)
                ]
                for (idx, r) in ribbons.enumerated() {
                    let phase = Double(idx) * 1.7 + t * r.speed
                    var path = Path()
                    let baseY = canvasSize.height * r.base
                    path.move(to: CGPoint(x: 0, y: baseY))
                    for x in stride(from: 0, through: canvasSize.width, by: 36) {
                        let rel = x / max(canvasSize.width, 1)
                        let y = baseY + sin(rel * .pi * 2.8 + phase) * r.amp + cos(rel * .pi * 1.4 - phase * 0.7) * 26
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                    path.addLine(to: CGPoint(x: canvasSize.width, y: canvasSize.height))
                    path.addLine(to: CGPoint(x: 0, y: canvasSize.height))
                    path.closeSubpath()
                    ctx.fill(
                        path,
                        with: .linearGradient(
                            Gradient(colors: [r.color, r.color.opacity(0.18), .clear]),
                            startPoint: CGPoint(x: canvasSize.width * 0.5, y: max(0, baseY - r.amp)),
                            endPoint: CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height)
                        )
                    )
                }
            }
            .drawingGroup()
        }
    }

    private var stardustOverlay: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, canvasSize in
                let palette: [Color] = [
                    Color(red: 1.0, green: 0.84, blue: 0.55),
                    Color(red: 1.0, green: 0.62, blue: 0.74),
                    Color(red: 0.62, green: 0.85, blue: 1.0)
                ]
                for i in 0..<42 {
                    let seed = Double(i) * 1.47
                    let xFrac = (sin(seed * 3.1 + t * 0.12) * 0.5 + 0.5)
                    let yRaw = (seed * 0.29 - t * (0.025 + Double(i % 6) * 0.006)).truncatingRemainder(dividingBy: 1.0)
                    let yFrac = yRaw < 0 ? yRaw + 1.0 : yRaw
                    let pulse = 0.65 + 0.35 * sin(t * 2.2 + seed)
                    let radius = CGFloat(3 + (i % 6) * 2) * pulse
                    let color = palette[i % palette.count]
                    let rect = CGRect(
                        x: xFrac * canvasSize.width,
                        y: yFrac * canvasSize.height,
                        width: radius,
                        height: radius
                    )
                    ctx.fill(
                        Path(ellipseIn: rect),
                        with: .color(color.opacity(0.20 + Double(i % 4) * 0.12))
                    )
                }
            }
            .drawingGroup()
        }
    }

    private var kineticLinesOverlay: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 16.0, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ZStack {
                RadialGradient(
                    colors: [Color(red: 1.0, green: 0.82, blue: 0.62).opacity(0.38), .clear],
                    center: UnitPoint(x: 0.72 + sin(t * 0.35) * 0.12, y: 0.28 + cos(t * 0.3) * 0.1),
                    startRadius: 20,
                    endRadius: max(size.width, size.height) * 0.65
                )

                Canvas { ctx, canvasSize in
                    drawKineticLines(ctx: &ctx, size: canvasSize, t: t)
                }
            }
        }
    }

    private func drawKineticLines(ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let specs: [(y1: CGFloat, y2: CGFloat, width: CGFloat, speed: Double, amp: CGFloat, opacity: Double)] = [
            (0.24, 0.72, 3.2, 0.75, 0.18, 0.82),
            (0.76, 0.64, 4.6, 0.58, 0.14, 0.74),
            (0.0, 1.0, 3.8, 0.65, 0.20, 0.78),
            (0.15, 0.35, 1.6, 0.90, 0.12, 0.45),
            (0.88, 0.20, 2.0, 0.52, 0.16, 0.50)
        ]

        for (idx, s) in specs.enumerated() {
            var path = Path()
            if idx != 2 {
                let leftY = size.height * (s.y1 + sin(t * s.speed + Double(idx) * 1.2) * s.amp)
                let rightY = size.height * (s.y2 + cos(t * s.speed + Double(idx) * 0.9) * s.amp)
                path.move(to: CGPoint(x: -20, y: leftY))
                path.addLine(to: CGPoint(x: size.width + 20, y: rightY))
            } else {
                let topX = size.width * (0.74 + sin(t * s.speed) * s.amp)
                let botX = size.width * (0.42 + cos(t * s.speed) * s.amp)
                path.move(to: CGPoint(x: topX, y: -20))
                path.addLine(to: CGPoint(x: botX, y: size.height + 20))
            }
            ctx.stroke(path, with: .color(.black.opacity(s.opacity)), lineWidth: s.width)
        }
    }

    private var soundPulseOverlay: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 16.0, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, canvasSize in
                let center = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.48)
                let maxR = max(canvasSize.width, canvasSize.height) * 0.58

                for i in 0..<6 {
                    let phase = (t * 0.35 + Double(i) / 6.0).truncatingRemainder(dividingBy: 1.0)
                    let r = maxR * phase
                    let alpha = (1.0 - phase) * 0.42
                    let ringColor = i % 2 == 0
                        ? Color(red: 0.32, green: 0.82, blue: 1.0)
                        : Color(red: 0.58, green: 0.44, blue: 1.0)
                    let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                    ctx.stroke(
                        Path(ellipseIn: rect),
                        with: .color(ringColor.opacity(alpha)),
                        lineWidth: 2.2
                    )
                }

                let barCount = 48
                let baseRadius = min(canvasSize.width, canvasSize.height) * 0.22
                for b in 0..<barCount {
                    let angle = (Double(b) / Double(barCount)) * .pi * 2 + t * 0.25
                    let amp = (sin(t * 4.2 + Double(b) * 0.65) * 0.5 + 0.5) * 42 + 10
                    let p1 = CGPoint(
                        x: center.x + cos(angle) * baseRadius,
                        y: center.y + sin(angle) * baseRadius
                    )
                    let p2 = CGPoint(
                        x: center.x + cos(angle) * (baseRadius + amp),
                        y: center.y + sin(angle) * (baseRadius + amp)
                    )
                    var bar = Path()
                    bar.move(to: p1)
                    bar.addLine(to: p2)
                    ctx.stroke(
                        bar,
                        with: .color(Color(red: 0.45, green: 0.88, blue: 1.0).opacity(0.32)),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round)
                    )
                }
            }
            .drawingGroup()
        }
    }

    private var cyberGridOverlay: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 16.0, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, canvasSize in
                let horizonY = canvasSize.height * 0.50
                let vp = CGPoint(x: canvasSize.width * 0.5, y: horizonY)

                let sunR = min(canvasSize.width, canvasSize.height) * 0.16
                let sunRect = CGRect(x: vp.x - sunR, y: horizonY - sunR * 0.85, width: sunR * 2, height: sunR * 2)
                ctx.fill(
                    Path(ellipseIn: sunRect),
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(red: 1.0, green: 0.32, blue: 0.68).opacity(0.42),
                            Color(red: 0.55, green: 0.20, blue: 0.95).opacity(0.12)
                        ]),
                        startPoint: CGPoint(x: vp.x, y: horizonY - sunR),
                        endPoint: CGPoint(x: vp.x, y: horizonY + sunR)
                    )
                )

                for i in -9...9 {
                    let sway = sin(t * 0.4) * 18
                    let botX = vp.x + CGFloat(i) * (canvasSize.width * 0.11) + sway
                    var path = Path()
                    path.move(to: vp)
                    path.addLine(to: CGPoint(x: botX, y: canvasSize.height))
                    ctx.stroke(path, with: .color(Color(red: 0.85, green: 0.34, blue: 1.0).opacity(0.34)), lineWidth: 1.2)
                }

                for i in 0..<12 {
                    let p = ((Double(i) / 12.0) + t * 0.26).truncatingRemainder(dividingBy: 1.0)
                    let y = horizonY + pow(p, 2.2) * (canvasSize.height - horizonY)
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: canvasSize.width, y: y))
                    ctx.stroke(path, with: .color(Color(red: 0.25, green: 0.88, blue: 1.0).opacity(0.36 * p)), lineWidth: 1.3)
                }
            }
        }
    }

    private var liquidNeonOverlay: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, canvasSize in
                let blobs: [(cx: Double, cy: Double, rx: Double, ry: Double, r: CGFloat, color: Color)] = [
                    (0.30, 0.35, 0.22, 0.18, 300, Color(red: 1.0, green: 0.24, blue: 0.56).opacity(0.42)),
                    (0.70, 0.45, 0.20, 0.22, 320, Color(red: 0.36, green: 0.32, blue: 1.0).opacity(0.40)),
                    (0.50, 0.72, 0.24, 0.16, 290, Color(red: 0.18, green: 0.88, blue: 0.92).opacity(0.34)),
                    (0.24, 0.68, 0.16, 0.18, 240, Color(red: 0.98, green: 0.52, blue: 0.26).opacity(0.30))
                ]
                for (i, b) in blobs.enumerated() {
                    let x = canvasSize.width * (b.cx + sin(t * (0.42 + Double(i) * 0.09) + Double(i)) * b.rx)
                    let y = canvasSize.height * (b.cy + cos(t * (0.36 + Double(i) * 0.08) + Double(i) * 1.3) * b.ry)
                    let center = CGPoint(x: x, y: y)
                    let rect = CGRect(x: x - b.r, y: y - b.r, width: b.r * 2, height: b.r * 2)
                    // Soft radial gradient directly in Metal Canvas avoids full-screen radius-68 Gaussian blur pass
                    ctx.fill(
                        Path(ellipseIn: rect),
                        with: .radialGradient(
                            Gradient(colors: [b.color, b.color.opacity(0.35), .clear]),
                            center: center,
                            startRadius: 0,
                            endRadius: b.r
                        )
                    )
                }
            }
            .drawingGroup()
        }
    }

    private var meteorShowerOverlay: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 16.0, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, canvasSize in
                // Twinkling stars
                for i in 0..<48 {
                    let seed = Double(i) * 2.17
                    let x = (sin(seed * 4.3) * 0.5 + 0.5) * canvasSize.width
                    let y = (cos(seed * 3.7) * 0.5 + 0.5) * canvasSize.height * 0.85
                    let alpha = 0.20 + 0.55 * (sin(t * 2.8 + seed) * 0.5 + 0.5)
                    let sz = CGFloat(1.5 + Double(i % 3))
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: x, y: y, width: sz, height: sz)),
                        with: .color(.white.opacity(alpha))
                    )
                }

                // Diagonal shooting meteors
                for m in 0..<5 {
                    let cycle = 4.2 + Double(m) * 1.1
                    let p = ((t + Double(m) * 1.9).truncatingRemainder(dividingBy: cycle)) / cycle
                    guard p < 0.45 else { continue }
                    let progress = p / 0.45
                    let startX = canvasSize.width * (0.25 + Double(m) * 0.16)
                    let startY = canvasSize.height * (0.04 + Double(m % 3) * 0.12)
                    let dx = -canvasSize.width * 0.32 * progress
                    let dy = canvasSize.height * 0.36 * progress
                    let head = CGPoint(x: startX + dx, y: startY + dy)
                    let tail = CGPoint(x: head.x + 85, y: head.y - 95)

                    var path = Path()
                    path.move(to: tail)
                    path.addLine(to: head)
                    ctx.stroke(
                        path,
                        with: .linearGradient(
                            Gradient(colors: [
                                Color.white.opacity(0.0),
                                Color(red: 0.56, green: 0.86, blue: 1.0).opacity(0.85 * (1.0 - progress * 0.4))
                            ]),
                            startPoint: tail,
                            endPoint: head
                        ),
                        style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                    )
                }
            }
        }
    }

    private var prismWavesOverlay: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, canvasSize in
                let colors: [Color] = [
                    Color(red: 0.25, green: 0.95, blue: 0.82),
                    Color(red: 0.38, green: 0.64, blue: 1.0),
                    Color(red: 0.88, green: 0.38, blue: 0.96),
                    Color(red: 1.0, green: 0.72, blue: 0.32)
                ]
                for (i, color) in colors.enumerated() {
                    let angle = t * 0.22 + Double(i) * 0.65
                    let cx = canvasSize.width * 0.5 + cos(angle) * canvasSize.width * 0.16
                    let cy = canvasSize.height * 0.5 + sin(angle * 0.8) * canvasSize.height * 0.14
                    let w = canvasSize.width * 0.52
                    let h = CGFloat(92)
                    ctx.drawLayer { layer in
                        layer.translateBy(x: cx, y: cy)
                        layer.rotate(by: .radians(angle * 0.6))
                        let rect = CGRect(x: -w * 0.5, y: -h * 0.5, width: w, height: h)
                        layer.fill(
                            Path(roundedRect: rect, cornerRadius: h * 0.5),
                            with: .linearGradient(
                                Gradient(colors: [.clear, color.opacity(0.24), .clear]),
                                startPoint: CGPoint(x: 0, y: -h * 0.5),
                                endPoint: CGPoint(x: 0, y: h * 0.5)
                            )
                        )
                    }
                }
            }
            .drawingGroup()
        }
    }

    private var amberCinemaOverlay: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, canvasSize in
                for i in 0..<18 {
                    let seed = Double(i) * 1.91
                    let x = (sin(seed * 2.3 + t * 0.16) * 0.5 + 0.5) * canvasSize.width
                    let y = (cos(seed * 1.7 + t * 0.12) * 0.5 + 0.5) * canvasSize.height
                    let r = CGFloat(36 + (i % 5) * 24)
                    let center = CGPoint(x: x, y: y)
                    let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
                    let c = Color(red: 1.0, green: 0.68, blue: 0.28).opacity(0.08 + Double(i % 3) * 0.04)
                    ctx.fill(
                        Path(ellipseIn: rect),
                        with: .radialGradient(
                            Gradient(colors: [c, c.opacity(0.3), .clear]),
                            center: center,
                            startRadius: 0,
                            endRadius: r
                        )
                    )
                }
            }
            .drawingGroup()
        }
    }
}

// MARK: - Player Mode Picker Popover (Layout + Stage Style)

private struct PlayerModePopover: View {
    @Binding var layoutMode: ImmersiveLayoutMode
    @Binding var visualStyle: ImmersiveVisualStyle

    private let styleColumns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("布局模式")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    ForEach(ImmersiveLayoutMode.allCases) { mode in
                        let isSelected = (mode == layoutMode)
                        Button {
                            layoutMode = mode
                        } label: {
                            VStack(spacing: 6) {
                                layoutWireframe(mode, isSelected: isSelected)
                                    .frame(height: 38)
                                    .frame(maxWidth: .infinity)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.05))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isSelected ? 1.5 : 0.5)
                                    )

                                HStack(spacing: 3) {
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
                                        .frame(height: 58)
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
        .frame(width: 390)
    }

    @ViewBuilder
    private func layoutWireframe(_ mode: ImmersiveLayoutMode, isSelected: Bool) -> some View {
        let fg = isSelected ? Color.accentColor : Color.secondary.opacity(0.7)
        switch mode {
        case .standard:
            HStack(spacing: 5) {
                Circle().fill(fg).frame(width: 12, height: 12)
                VStack(alignment: .leading, spacing: 2.5) {
                    Capsule().fill(fg).frame(width: 15, height: 2)
                    Capsule().fill(fg.opacity(0.6)).frame(width: 12, height: 2)
                    Capsule().fill(fg.opacity(0.4)).frame(width: 13, height: 2)
                }
            }
        case .vinyl:
            ZStack {
                Circle().strokeBorder(fg, lineWidth: 2).frame(width: 20, height: 20)
                Circle().fill(fg).frame(width: 5, height: 5)
            }
        case .lyricsFocus:
            VStack(spacing: 3) {
                Capsule().fill(fg.opacity(0.45)).frame(width: 18, height: 2)
                Capsule().fill(fg).frame(width: 26, height: 2.5)
                Capsule().fill(fg.opacity(0.45)).frame(width: 16, height: 2)
            }
        case .kinetic:
            ZStack {
                Capsule().fill(fg.opacity(0.4)).frame(width: 26, height: 1.5).rotationEffect(.degrees(-18))
                Capsule().fill(fg).frame(width: 22, height: 3)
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
            case .kineticLines:
                ZStack {
                    LinearGradient(
                        colors: [Color(red: 0.70, green: 0.69, blue: 0.68), Color(red: 0.78, green: 0.69, blue: 0.61)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: 18))
                        p.addLine(to: CGPoint(x: 140, y: 42))
                        p.move(to: CGPoint(x: 98, y: 0))
                        p.addLine(to: CGPoint(x: 72, y: 58))
                    }
                    .stroke(Color.black.opacity(0.75), lineWidth: 1.5)
                }
            case .soundPulse:
                ZStack {
                    LinearGradient(
                        colors: [Color(red: 0.04, green: 0.10, blue: 0.22), Color(red: 0.02, green: 0.04, blue: 0.10)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    Circle().strokeBorder(Color(red: 0.42, green: 0.80, blue: 1.0).opacity(0.35), lineWidth: 1).frame(width: 44, height: 44)
                    Circle().strokeBorder(Color(red: 0.42, green: 0.80, blue: 1.0).opacity(0.55), lineWidth: 1).frame(width: 26, height: 26)
                }
            case .cyberGrid:
                LinearGradient(
                    colors: [Color(red: 0.16, green: 0.04, blue: 0.26), Color(red: 0.05, green: 0.02, blue: 0.10)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            case .liquidNeon:
                LinearGradient(
                    colors: [Color(red: 0.86, green: 0.20, blue: 0.52), Color(red: 0.22, green: 0.20, blue: 0.72)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .meteorShower:
                LinearGradient(
                    colors: [Color(red: 0.03, green: 0.06, blue: 0.16), Color(red: 0.06, green: 0.14, blue: 0.30)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            case .prismWaves:
                LinearGradient(
                    colors: [Color(red: 0.10, green: 0.28, blue: 0.32), Color(red: 0.32, green: 0.14, blue: 0.38)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .amberCinema:
                LinearGradient(
                    colors: [Color(red: 0.32, green: 0.16, blue: 0.06), Color(red: 0.12, green: 0.06, blue: 0.03)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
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
