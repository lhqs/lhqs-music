import Core
import SwiftUI

public struct RecentPlaysView: View {
    @Bindable var store: LibraryStore
    @Bindable var coordinator: PlayerCoordinator
    @State private var inspectingTrack: TrackRow?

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

            if store.recentPlays.isEmpty && store.isSecondaryLoading {
                TrackListSkeletonView()
            } else if store.recentPlays.isEmpty {
                ContentUnavailableView(
                    "暂无播放记录",
                    systemImage: "clock",
                    description: Text("播放任意歌曲后，记录会自动显示在这里。")
                )
            } else {
                let tracks = store.recentPlays.map(\.track)
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(store.recentPlays.enumerated()), id: \.element.id) { index, entry in
                            TrackListRow(
                                track: entry.track,
                                trailingText: entry.playedAt.formatted(date: .abbreviated, time: .shortened),
                                isPlaying: coordinator.playback.currentTrack?.id == entry.track.id,
                                artworkCache: store.artworkCache,
                                playlists: store.playlists,
                                onPlay: { coordinator.playAll(tracks, startingAt: index) },
                                onEnqueue: { coordinator.enqueue(entry.track) },
                                onAddToPlaylist: { store.addTrack(entry.track.id, toPlaylist: $0) },
                                onInspect: { inspectingTrack = entry.track }
                            )
                        }
                    }
                    .padding(10)
                }
            }
        }
        .navigationTitle("最近播放")
        .sheet(item: $inspectingTrack) { track in
            TrackDetailSheet(track: track, store: store)
        }
    }
}
