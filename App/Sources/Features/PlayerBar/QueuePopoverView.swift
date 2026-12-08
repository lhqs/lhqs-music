import Core
import SwiftUI

public struct QueuePopoverView: View {
    @Bindable var coordinator: PlayerCoordinator
    let artworkCache: ArtworkCache

    public init(coordinator: PlayerCoordinator, artworkCache: ArtworkCache) {
        self.coordinator = coordinator
        self.artworkCache = artworkCache
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("播放队列 (\(coordinator.queue.items.count))")
                    .font(.headline)
                Spacer()
                if !coordinator.queue.items.isEmpty {
                    Button("清空", role: .destructive) {
                        coordinator.clearQueue()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            if coordinator.queue.items.isEmpty {
                ContentUnavailableView(
                    "队列为空",
                    systemImage: "list.bullet",
                    description: Text("双击歌曲或在列表中点击「播放全部」开始播放。")
                )
                .frame(height: 240)
            } else {
                List {
                    ForEach(Array(coordinator.queue.items.enumerated()), id: \.element.id) { index, item in
                        let isCurrent = index == coordinator.queue.currentIndex
                        HStack(spacing: 10) {
                            Group {
                                if isCurrent {
                                    Image(systemName: "speaker.wave.2.fill")
                                        .foregroundStyle(Color.accentColor)
                                } else {
                                    Text("\(index + 1)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                            }
                            .frame(width: 20, alignment: .center)

                            ArtworkThumbnailView(
                                artworkHash: item.track.artworkHash,
                                artworkCache: artworkCache,
                                size: 30
                            )

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.track.title)
                                    .font(.callout)
                                    .fontWeight(isCurrent ? .semibold : .regular)
                                    .foregroundStyle(isCurrent ? Color.accentColor : .primary)
                                    .lineLimit(1)
                                Text(item.track.artist.isEmpty ? "未知艺术家" : item.track.artist)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }

                            Spacer()

                            Text(item.track.formattedDuration)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()

                            Button {
                                coordinator.removeFromQueue(at: index)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 3)
                        .padding(.horizontal, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isCurrent ? Color.accentColor.opacity(0.08) : Color.clear)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            coordinator.jumpToQueueIndex(index)
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .frame(width: 360, height: 380)
    }
}
