import Core
import SwiftUI

public struct AlbumsView: View {
    @Bindable var store: LibraryStore
    @Bindable var coordinator: PlayerCoordinator
    @State private var selectedAlbum: AlbumGroup?

    private let columns = [
        GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 18)
    ]

    public init(store: LibraryStore, coordinator: PlayerCoordinator) {
        self.store = store
        self.coordinator = coordinator
    }

    public var body: some View {
        Group {
            if let album = selectedAlbum {
                albumDetailView(album)
            } else if store.albums.isEmpty {
                ContentUnavailableView(
                    "暂无专辑",
                    systemImage: "square.stack",
                    description: Text("请先在「设置」中添加并扫描音乐目录。")
                )
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 20) {
                        ForEach(store.albums) { album in
                            Button {
                                selectedAlbum = album
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    ArtworkThumbnailView(
                                        artworkHash: album.artworkHash,
                                        artworkCache: store.artworkCache,
                                        size: 150
                                    )
                                    Text(album.displayAlbum)
                                        .font(.callout)
                                        .fontWeight(.medium)
                                        .lineLimit(1)
                                    Text("\(album.displayArtist) · \(album.trackCount) 首")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(width: 150, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(20)
                }
            }
        }
        .navigationTitle(selectedAlbum?.displayAlbum ?? "专辑")
    }

    private func albumDetailView(_ album: AlbumGroup) -> some View {
        let tracks = store.tracks(for: album)
        return VStack(spacing: 0) {
            HStack(spacing: 16) {
                ArtworkThumbnailView(
                    artworkHash: album.artworkHash,
                    artworkCache: store.artworkCache,
                    size: 96
                )
                VStack(alignment: .leading, spacing: 6) {
                    Text(album.displayAlbum)
                        .font(.title2)
                        .fontWeight(.semibold)
                    Text(album.displayArtist)
                        .font(.body)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        Button {
                            coordinator.playAll(tracks, startingAt: 0)
                        } label: {
                            Label("播放专辑", systemImage: "play.fill")
                        }
                        .disabled(tracks.isEmpty)

                        Button("返回专辑列表") {
                            selectedAlbum = nil
                        }
                    }
                }
                Spacer()
            }
            .padding(16)

            Divider()

            List {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { index, row in
                    let isPlaying = coordinator.playback.currentTrack?.id == row.id
                    HStack {
                        Text("\(index + 1)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .frame(width: 28, alignment: .trailing)
                        Text(row.title)
                            .fontWeight(isPlaying ? .semibold : .regular)
                            .foregroundStyle(isPlaying ? Color.accentColor : .primary)
                            .lineLimit(1)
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
    }
}
