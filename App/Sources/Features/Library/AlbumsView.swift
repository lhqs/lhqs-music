import Core
import SwiftUI

public struct AlbumsView: View {
    @Bindable var store: LibraryStore
    @Bindable var coordinator: PlayerCoordinator
    @State private var selectedAlbum: AlbumGroup?
    @State private var inspectingTrack: TrackRow?

    private let columns = [
        GridItem(.adaptive(minimum: 160, maximum: 200), spacing: 20)
    ]

    public init(store: LibraryStore, coordinator: PlayerCoordinator) {
        self.store = store
        self.coordinator = coordinator
    }

    public var body: some View {
        Group {
            if let album = selectedAlbum {
                albumDetailView(album)
            } else if store.albums.isEmpty && (store.isSecondaryLoading || store.isScanning) {
                AlbumsGridSkeletonView()
            } else if store.albums.isEmpty {
                ContentUnavailableView(
                    "暂无专辑",
                    systemImage: "square.stack",
                    description: Text("请先在「设置」中添加并扫描音乐目录。")
                )
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 22) {
                        ForEach(store.albums) { album in
                            AlbumCardView(
                                album: album,
                                artworkCache: store.artworkCache,
                                onSelect: { selectedAlbum = album },
                                onPlay: {
                                    let tracks = store.tracks(for: album)
                                    coordinator.playAll(tracks, startingAt: 0)
                                }
                            )
                        }
                    }
                    .padding(22)
                }
            }
        }
        .navigationTitle(selectedAlbum?.displayAlbum ?? "专辑")
        .sheet(item: $inspectingTrack) { track in
            TrackDetailSheet(track: track, store: store)
        }
    }

    private func albumDetailView(_ album: AlbumGroup) -> some View {
        let tracks = store.tracks(for: album)
        let totalSeconds = tracks.reduce(0.0) { $0 + $1.duration }
        let totalMinutes = Int(totalSeconds / 60)

        return VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 20) {
                ArtworkThumbnailView(
                    artworkHash: album.artworkHash,
                    artworkCache: store.artworkCache,
                    size: 128,
                    cornerRadius: 12,
                    showsShadow: true
                )

                VStack(alignment: .leading, spacing: 6) {
                    Text(album.displayAlbum)
                        .font(.title2)
                        .fontWeight(.bold)
                        .lineLimit(2)

                    Text(album.displayArtist)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .fontWeight(.regular)

                    Text("\(tracks.count) 首歌曲 · 约 \(max(1, totalMinutes)) 分钟")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        Button {
                            coordinator.playAll(tracks, startingAt: 0)
                        } label: {
                            Label("播放专辑", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(tracks.isEmpty)

                        Button {
                            if coordinator.queue.playMode != .shuffle {
                                coordinator.queue.setPlayMode(.shuffle)
                            }
                            let start = tracks.isEmpty ? 0 : Int.random(in: 0..<tracks.count)
                            coordinator.playAll(tracks, startingAt: start)
                        } label: {
                            Label("随机播放", systemImage: "shuffle")
                        }
                        .disabled(tracks.isEmpty)

                        Spacer()

                        Button {
                            selectedAlbum = nil
                        } label: {
                            Label("返回专辑列表", systemImage: "chevron.left")
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .padding(20)
            .background(.bar)

            Divider()

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { index, row in
                        TrackListRow(
                            track: row,
                            index: index,
                            isPlaying: coordinator.playback.currentTrack?.id == row.id,
                            showArtwork: false,
                            artworkCache: store.artworkCache,
                            playlists: store.playlists,
                            onPlay: { coordinator.playAll(tracks, startingAt: index) },
                            onEnqueue: { coordinator.enqueue(row) },
                            onAddToPlaylist: { store.addTrack(row.id, toPlaylist: $0) },
                            onInspect: { inspectingTrack = row }
                        )
                    }
                }
                .padding(12)
            }
        }
    }
}

private struct AlbumCardView: View {
    let album: AlbumGroup
    let artworkCache: ArtworkCache
    let onSelect: () -> Void
    let onPlay: () -> Void

    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomTrailing) {
                ArtworkThumbnailView(
                    artworkHash: album.artworkHash,
                    artworkCache: artworkCache,
                    size: 160,
                    cornerRadius: 10,
                    showsShadow: isHovering
                )

                if isHovering {
                    Button(action: onPlay) {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 34))
                            .foregroundStyle(.white, Color.accentColor)
                            .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                    }
                    .buttonStyle(.plain)
                    .padding(8)
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .onTapGesture(perform: onSelect)

            VStack(alignment: .leading, spacing: 2) {
                Text(album.displayAlbum)
                    .font(.callout)
                    .fontWeight(.medium)
                    .lineLimit(1)

                Text("\(album.displayArtist) · \(album.trackCount) 首")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .onTapGesture(perform: onSelect)
        }
        .frame(width: 160, alignment: .leading)
        .scaleEffect(isHovering ? 1.02 : 1.0)
        .animation(.easeOut(duration: 0.16), value: isHovering)
        .onHover { hovering in
            isHovering = hovering
        }
    }
}
