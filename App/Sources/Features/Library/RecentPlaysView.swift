import Core
import SwiftUI

public struct RecentPlaysView: View {
    @Bindable var store: LibraryStore
    @Bindable var coordinator: PlayerCoordinator

    public init(store: LibraryStore, coordinator: PlayerCoordinator) {
        self.store = store
        self.coordinator = coordinator
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("最近播放 (\(store.recentPlays.count))")
                    .font(.headline)
                Spacer()
                if !store.recentPlays.isEmpty {
                    Button("清空历史", role: .destructive) {
                        store.clearHistory()
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            if store.recentPlays.isEmpty {
                ContentUnavailableView(
                    "暂无播放记录",
                    systemImage: "clock",
                    description: Text("播放任意歌曲后，记录会自动显示在这里。")
                )
            } else {
                let tracks = store.recentPlays.map(\.track)
                List {
                    ForEach(Array(store.recentPlays.enumerated()), id: \.element.id) { index, entry in
                        let isPlaying = coordinator.playback.currentTrack?.id == entry.track.id
                        HStack(spacing: 10) {
                            ArtworkThumbnailView(
                                artworkHash: entry.track.artworkHash,
                                artworkCache: store.artworkCache,
                                size: 30
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.track.title)
                                    .fontWeight(isPlaying ? .semibold : .regular)
                                    .foregroundStyle(isPlaying ? Color.accentColor : .primary)
                                    .lineLimit(1)
                                Text(entry.track.artist.isEmpty ? "未知艺术家" : entry.track.artist)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text(entry.playedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            coordinator.playAll(tracks, startingAt: index)
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .navigationTitle("最近播放")
    }
}
