import Core
import SwiftUI

public struct PlayerBarView: View {
    @Bindable var coordinator: PlayerCoordinator
    let artworkCache: ArtworkCache

    @State private var isScrubbing = false
    @State private var scrubTime: Double = 0
    @State private var showQueue = false
    @State private var showLyrics = false

    public init(coordinator: PlayerCoordinator, artworkCache: ArtworkCache) {
        self.coordinator = coordinator
        self.artworkCache = artworkCache
    }

    public var body: some View {
        let playback = coordinator.playback
        let queue = coordinator.queue
        let displayedTime = isScrubbing ? scrubTime : playback.currentTime
        let totalDuration = max(playback.duration, 0)

        HStack(spacing: 16) {
            // Left: Artwork & Track Info
            HStack(spacing: 10) {
                ArtworkThumbnailView(
                    artworkHash: playback.currentTrack?.artworkHash,
                    artworkCache: artworkCache,
                    size: 44
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(playback.currentTrack?.title ?? "未在播放")
                        .font(.callout)
                        .fontWeight(.medium)
                        .lineLimit(1)
                    Text(playback.currentTrack.map { $0.artist.isEmpty ? "未知艺术家" : $0.artist } ?? "选择一首歌曲开始播放")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(width: 240, alignment: .leading)

            Spacer(minLength: 12)

            // Center: Controls & Seek Bar
            VStack(spacing: 4) {
                HStack(spacing: 18) {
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
                        Image(systemName: playback.status == .playing ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 28))
                    }
                    .buttonStyle(.plain)
                    .disabled(playback.currentTrack == nil && queue.items.isEmpty)

                    Button {
                        coordinator.playNext()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.body)
                    }
                    .buttonStyle(.plain)
                    .disabled(queue.items.isEmpty)
                }

                HStack(spacing: 8) {
                    Text(formatTime(displayedTime))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(width: 38, alignment: .trailing)

                    Slider(
                        value: Binding(
                            get: { min(displayedTime, max(totalDuration, 1)) },
                            set: { newValue in
                                scrubTime = newValue
                            }
                        ),
                        in: 0...max(totalDuration, 1),
                        onEditingChanged: { editing in
                            if editing {
                                scrubTime = playback.currentTime
                                isScrubbing = true
                            } else {
                                isScrubbing = false
                                playback.seek(to: scrubTime)
                            }
                        }
                    )
                    .controlSize(.small)
                    .disabled(playback.currentTrack == nil || totalDuration <= 0)

                    Text(formatTime(totalDuration))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(width: 38, alignment: .leading)
                }
                .frame(maxWidth: 420)
            }

            Spacer(minLength: 12)

            // Right: Mode, Volume, Queue
            HStack(spacing: 12) {
                Button {
                    coordinator.cyclePlayMode()
                } label: {
                    Image(systemName: playModeIcon(queue.playMode))
                        .font(.body)
                        .foregroundStyle(queue.playMode == .sequential ? Color.secondary : Color.accentColor)
                }
                .buttonStyle(.plain)
                .help(playModeLabel(queue.playMode))

                HStack(spacing: 4) {
                    Image(systemName: playback.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { Double(playback.volume) },
                            set: { playback.setVolume(Float($0)) }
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
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.secondary.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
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
                        if !queue.items.isEmpty {
                            Text("\(queue.items.count)")
                                .font(.caption2)
                                .monospacedDigit()
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showQueue, arrowEdge: .top) {
                    QueuePopoverView(coordinator: coordinator, artworkCache: artworkCache)
                }
            }
            .frame(minWidth: 260, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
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
