import AppKit
import Core
import SwiftUI

public struct MenuBarPlayerView: View {
    @Bindable var coordinator: PlayerCoordinator
    let artworkCache: ArtworkCache

    public init(coordinator: PlayerCoordinator, artworkCache: ArtworkCache) {
        self.coordinator = coordinator
        self.artworkCache = artworkCache
    }

    public var body: some View {
        let playback = coordinator.playback
        let queue = coordinator.queue
        let track = playback.currentTrack
        let isPlaying = playback.status == .playing
        let totalDuration = max(playback.duration, 0)

        VStack(spacing: 14) {
            // Track Header
            HStack(spacing: 12) {
                ArtworkThumbnailView(
                    artworkHash: track?.artworkHash,
                    artworkCache: artworkCache,
                    size: 48,
                    cornerRadius: 8,
                    showsShadow: track != nil
                )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(track?.title ?? "未在播放")
                            .font(.callout)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                        if let ext = track?.fileExtension {
                            FormatBadge(ext)
                        }
                    }

                    Text(track.map { $0.artist.isEmpty ? "未知艺术家" : $0.artist } ?? "选择一首歌曲开始播放")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }

            // Progress Bar
            VStack(spacing: 4) {
                InteractiveSeekBar(
                    currentTime: playback.uiProgressTime,
                    duration: totalDuration,
                    isEnabled: track != nil && totalDuration > 0
                ) { target in
                    playback.seek(to: target)
                }

                HStack {
                    Text(formatTime(playback.uiProgressTime))
                    Spacer()
                    Text(formatTime(totalDuration))
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }

            // Transport Controls
            HStack(spacing: 20) {
                Button {
                    coordinator.cyclePlayMode()
                } label: {
                    Image(systemName: playModeIcon(queue.playMode))
                        .font(.callout)
                        .foregroundStyle(queue.playMode == .sequential ? Color.secondary : Color.accentColor)
                }
                .buttonStyle(.plain)

                Button {
                    coordinator.playPrevious()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.body)
                }
                .buttonStyle(.plain)
                .disabled(queue.items.isEmpty)

                Button {
                    playback.togglePlayPause()
                } label: {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 30))
                }
                .buttonStyle(.plain)
                .disabled(track == nil && queue.items.isEmpty)

                Button {
                    coordinator.playNext()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.body)
                }
                .buttonStyle(.plain)
                .disabled(queue.items.isEmpty)

                HStack(spacing: 4) {
                    Image(systemName: playback.volume <= 0.001 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { Double(playback.volume) },
                            set: { playback.setVolume(Float($0)) }
                        ),
                        in: 0...1
                    )
                    .controlSize(.mini)
                    .frame(width: 60)
                }
            }

            Divider()

            // Footer Actions
            HStack {
                Button("显示主窗口") {
                    NSApp.activate(ignoringOtherApps: true)
                    if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
                        window.makeKeyAndOrderFront(nil)
                    }
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(Color.accentColor)

                Spacer()

                Button("退出") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(width: 300)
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
