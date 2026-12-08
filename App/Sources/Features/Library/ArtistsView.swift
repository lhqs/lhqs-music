import Core
import SwiftUI

public struct ArtistsView: View {
    @Bindable var store: LibraryStore
    @Bindable var coordinator: PlayerCoordinator
    @State private var selectedArtist: ArtistGroup?

    public init(store: LibraryStore, coordinator: PlayerCoordinator) {
        self.store = store
        self.coordinator = coordinator
    }

    public var body: some View {
        Group {
            if store.artists.isEmpty {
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
                    .frame(minWidth: 220, idealWidth: 260, maxWidth: 340)

                    artistTracksDetail
                        .frame(minWidth: 360)
                }
            }
        }
        .navigationTitle("艺术家")
        .onAppear {
            if selectedArtist == nil {
                selectedArtist = store.artists.first
            }
        }
    }

    @ViewBuilder
    private var artistTracksDetail: some View {
        if let artist = selectedArtist {
            let tracks = store.tracks(for: artist)
            VStack(spacing: 0) {
                HStack {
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
                    .disabled(tracks.isEmpty)
                }
                .padding(14)

                Divider()

                List {
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { index, row in
                        let isPlaying = coordinator.playback.currentTrack?.id == row.id
                        HStack {
                            ArtworkThumbnailView(
                                artworkHash: row.artworkHash,
                                artworkCache: store.artworkCache,
                                size: 28
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.title)
                                    .fontWeight(isPlaying ? .semibold : .regular)
                                    .foregroundStyle(isPlaying ? Color.accentColor : .primary)
                                    .lineLimit(1)
                                Text(row.album.isEmpty ? "—" : row.album)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text(row.formattedDuration)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            coordinator.playAll(tracks, startingAt: index)
                        }
                    }
                }
                .listStyle(.inset)
            }
        } else {
            ContentUnavailableView("选择一位艺术家", systemImage: "music.mic")
        }
    }
}
