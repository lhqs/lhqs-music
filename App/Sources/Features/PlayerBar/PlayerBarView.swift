import Core
import SwiftUI

public struct PlayerBarView: View {
    @Bindable var coordinator: PlayerCoordinator
    let artworkCache: ArtworkCache
    var isObscured: Bool = false
    var onOpenImmersive: (() -> Void)?

    @State private var showQueue = false
    @State private var showLyrics = false
    @State private var isHoveringTrack = false
    @State private var lastNonZeroVolume: Float = 0.8

    public init(
        coordinator: PlayerCoordinator,
        artworkCache: ArtworkCache,
        isObscured: Bool = false,
        onOpenImmersive: (() -> Void)? = nil
    ) {
        self.coordinator = coordinator
        self.artworkCache = artworkCache
        self.isObscured = isObscured
        self.onOpenImmersive = onOpenImmersive
    }

    public var body: some View {
        let playback = coordinator.playback
        let queue = coordinator.queue
        let currentTrack = playback.currentTrack

        HStack(spacing: 16) {
            // Left: Artwork & Track Info (click to open Immersive Player)
            Button {
                if currentTrack != nil {
                    onOpenImmersive?()
                }
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        ArtworkThumbnailView(
                            artworkHash: currentTrack?.artworkHash,
                            artworkCache: artworkCache,
                            size: 48,
                            cornerRadius: 8,
                            showsShadow: currentTrack != nil
                        )

                        if currentTrack != nil && isHoveringTrack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(.black.opacity(0.45))
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.caption)
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(width: 48, height: 48)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(currentTrack?.title ?? "未在播放")
                                .font(.callout)
                                .fontWeight(.semibold)
                                .lineLimit(1)

                            if let ext = currentTrack?.fileExtension {
                                FormatBadge(ext)
                            }
                        }

                        Text(currentTrack.map { $0.artist.isEmpty ? "未知艺术家" : $0.artist } ?? "选择一首歌曲开始播放")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                isHoveringTrack = hovering
            }
            .help(currentTrack != nil ? "进入沉浸全屏播放" : "")
            .frame(width: 260, alignment: .leading)

            Spacer(minLength: 8)

            // Center: Controls & Interactive Seek Bar
            VStack(spacing: 4) {
                HStack(spacing: 20) {
                    Button {
                        coordinator.cyclePlayMode()
                    } label: {
                        Image(systemName: playModeIcon(queue.playMode))
                            .font(.callout)
                            .foregroundStyle(queue.playMode == .sequential ? Color.secondary : Color.accentColor)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help(playModeLabel(queue.playMode))

                    Button {
                        coordinator.playPrevious()
                    } label: {
                        Image(systemName: "backward.fill")
                            .font(.body)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .disabled(queue.items.isEmpty)

                    Button {
                        playback.togglePlayPause()
                    } label: {
                        Image(systemName: playback.status == .playing ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(Color.primary)
                    }
                    .buttonStyle(.plain)
                    .disabled(currentTrack == nil && queue.items.isEmpty)

                    Button {
                        coordinator.playNext()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.body)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .disabled(queue.items.isEmpty)

                    // Symmetry spacer for playMode button
                    Color.clear
                        .frame(width: 24, height: 24)
                }

                if !isObscured {
                    PlayerBarSeekSection(playback: playback)
                        .frame(maxWidth: 440)
                } else {
                    Color.clear
                        .frame(maxWidth: 440, maxHeight: 16)
                }
            }

            Spacer(minLength: 8)

            // Right: Volume, Lyrics, Queue
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Button {
                        if playback.volume > 0 {
                            lastNonZeroVolume = playback.volume
                            playback.setVolume(0)
                        } else {
                            playback.setVolume(lastNonZeroVolume > 0 ? lastNonZeroVolume : 0.8)
                        }
                    } label: {
                        Image(systemName: volumeIcon(playback.volume))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 16)
                    }
                    .buttonStyle(.plain)
                    .help(playback.volume == 0 ? "取消静音" : "静音")

                    Slider(
                        value: Binding(
                            get: { Double(playback.volume) },
                            set: { newVal in
                                let f = Float(newVal)
                                if f > 0 { lastNonZeroVolume = f }
                                playback.setVolume(f)
                            }
                        ),
                        in: 0...1
                    )
                    .controlSize(.small)
                    .frame(width: 80)
                }

                Button {
                    showLyrics.toggle()
                } label: {
                    Image(systemName: "quote.bubble")
                        .font(.callout)
                        .foregroundStyle(showLyrics ? Color.accentColor : .primary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(showLyrics ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)
                .help("歌词")
                .popover(isPresented: $showLyrics, arrowEdge: .top) {
                    LyricsPopoverView(coordinator: coordinator)
                }

                Button {
                    showQueue.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "list.bullet")
                            .font(.callout)
                        if !queue.items.isEmpty {
                            Text("\(queue.items.count)")
                                .font(.caption2)
                                .fontWeight(.medium)
                                .monospacedDigit()
                        }
                    }
                    .foregroundStyle(showQueue ? Color.accentColor : .primary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(showQueue ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.06))
                    )
                }
                .buttonStyle(.plain)
                .help("播放队列")
                .popover(isPresented: $showQueue, arrowEdge: .top) {
                    QueuePopoverView(coordinator: coordinator, artworkCache: artworkCache)
                }

                if currentTrack != nil, let onOpenImmersive {
                    Button(action: onOpenImmersive) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.primary.opacity(0.06))
                            )
                    }
                    .buttonStyle(.plain)
                    .help("沉浸播放")
                }
            }
            .frame(minWidth: 260, alignment: .trailing)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.regularMaterial)
    }

    private func volumeIcon(_ volume: Float) -> String {
        if volume <= 0.001 { return "speaker.slash.fill" }
        if volume < 0.4 { return "speaker.wave.1.fill" }
        return "speaker.wave.2.fill"
    }

    private func playModeIcon(_ mode: PlayMode) -> String {
        switch mode {
        case .sequential: "arrow.right"
        case .repeatAll: "repeat"
        case .shuffle: "shuffle"
        case .repeatOne: "repeat.1"
        }
    }

    private func playModeLabel(_ mode: PlayMode) -> String {
        switch mode {
        case .sequential: "顺序播放"
        case .repeatAll: "列表循环"
        case .shuffle: "随机播放"
        case .repeatOne: "单曲循环"
        }
    }
}

/// Isolated subview so 4x/sec `playback.currentTime` updates ONLY re-render the seek bar & timestamps,
/// never invalidating artwork, track labels, volume slider, or popovers.
private struct PlayerBarSeekSection: View {
    @Bindable var playback: PlaybackController

    var body: some View {
        let totalDuration = max(playback.duration, 0)
        let displayTime = playback.uiProgressTime
        HStack(spacing: 8) {
            Text(formatTime(displayTime))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(width: 38, alignment: .trailing)

            InteractiveSeekBar(
                currentTime: displayTime,
                duration: totalDuration,
                isEnabled: playback.currentTrack != nil && totalDuration > 0
            ) { target in
                playback.seek(to: target)
            }

            Text(formatTime(totalDuration))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(width: 38, alignment: .leading)
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
