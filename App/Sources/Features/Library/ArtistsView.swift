import Core
import SwiftUI

public struct ArtistsView: View {
    @Bindable var store: LibraryStore
    @Bindable var coordinator: PlayerCoordinator
    @State private var selectedArtist: ArtistGroup?
    @State private var inspectingTrack: TrackRow?

    public init(store: LibraryStore, coordinator: PlayerCoordinator) {
        self.store = store
        self.coordinator = coordinator
    }

    public var body: some View {
        Group {
            if store.artists.isEmpty && (store.isSecondaryLoading || store.isScanning) {
                SplitListSkeletonView(showAvatar: true)
            } else if store.artists.isEmpty {
                ContentUnavailableView(
                    "暂无艺术家",
                    systemImage: "music.mic",
                    description: Text("请先在「设置」中添加并扫描音乐目录。")
                )
            } else {
                HSplitView {
                    List(store.artists, selection: $selectedArtist) { artist in
                        HStack(spacing: 10) {
                            ArtworkThumbnailView(
                                artworkHash: artist.artworkHash,
                                artworkCache: store.artworkCache,
                                size: 32
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(artist.displayArtist)
                                    .lineLimit(1)
                                Text("\(artist.albumCount) 张专辑 · \(artist.trackCount) 首")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tag(artist)
                    }
                    .frame(minWidth: 220, idealWidth: 260, maxWidth: 340, maxHeight: .infinity)

                    artistTracksDetail
                        .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("艺术家")
        .onAppear {
            if selectedArtist == nil {
                selectedArtist = store.artists.first
            }
        }
        .onChange(of: store.artists) { _, newArtists in
            if selectedArtist == nil {
                selectedArtist = newArtists.first
            }
        }
        .sheet(item: $inspectingTrack) { track in
            TrackDetailSheet(track: track, store: store)
        }
    }

    @ViewBuilder
    private var artistTracksDetail: some View {
        if let artist = selectedArtist {
            let tracks = store.tracks(for: artist)
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    ArtworkThumbnailView(
                        artworkHash: artist.artworkHash,
                        artworkCache: store.artworkCache,
                        size: 52,
                        cornerRadius: 26,
                        showsShadow: true
                    )
                    VStack(alignment: .leading, spacing: 4) {
                        Text(artist.displayArtist)
                            .font(.title3)
                            .fontWeight(.semibold)
                        Text("\(artist.albumCount) 张专辑 · \(tracks.count) 首歌曲")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        coordinator.playAll(tracks, startingAt: 0)
                    } label: {
                        Label("播放全部", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(tracks.isEmpty)
                }
                .padding(16)
                .background(.bar)

                Divider()

                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(tracks.enumerated()), id: \.element.id) { index, row in
                            TrackListRow(
                                track: row,
                                subtitle: row.album.isEmpty ? "未知专辑" : row.album,
                                isPlaying: coordinator.playback.currentTrack?.id == row.id,
                                artworkCache: store.artworkCache,
                                playlists: store.playlists,
                                onPlay: { coordinator.playAll(tracks, startingAt: index) },
                                onEnqueue: { coordinator.enqueue(row) },
                                onAddToPlaylist: { store.addTrack(row.id, toPlaylist: $0) },
                                onInspect: { inspectingTrack = row }
                            )
                        }
                    }
                    .padding(10)
                }
            }
        } else {
            ContentUnavailableView("选择一位艺术家", systemImage: "music.mic")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
