import AppKit
import Core
import SwiftUI

public struct LibraryView: View {
    @Bindable var store: LibraryStore
    @Bindable var coordinator: PlayerCoordinator
    @State private var selectedTrackId: TrackRow.ID?
    @State private var inspectingTrack: TrackRow?
    @State private var sortOrder: [KeyPathComparator<TrackRow>] = [
        KeyPathComparator(\.dateAdded, order: .reverse)
    ]

    public init(store: LibraryStore, coordinator: PlayerCoordinator) {
        self.store = store
        self.coordinator = coordinator
    }

    public var body: some View {
        VStack(spacing: 0) {
            searchBar
            Divider()

            if store.trackRows.isEmpty {
                ContentUnavailableView(
                    store.searchQuery.isEmpty ? "暂无歌曲" : "未找到匹配的歌曲",
                    systemImage: store.searchQuery.isEmpty ? "music.note" : "magnifyingglass",
                    description: Text(
                        store.searchQuery.isEmpty
                            ? "请前往「设置」添加本地音乐目录。"
                            : "尝试缩短关键词或检查拼写（支持 1–2 字中文及繁简体）。"
                    )
                )
            } else {
                Table(store.trackRows, selection: $selectedTrackId, sortOrder: $sortOrder) {
                    TableColumn("标题", value: \.title) { row in
                        let isPlaying = coordinator.playback.currentTrack?.id == row.id
                        HStack(spacing: 8) {
                            ArtworkThumbnailView(
                                artworkHash: row.artworkHash,
                                artworkCache: store.artworkCache,
                                size: 28
                            )
                            Text(row.title)
                                .fontWeight(isPlaying ? .semibold : .regular)
                                .foregroundStyle(isPlaying ? Color.accentColor : .primary)
                                .lineLimit(1)
                        }
                    }
                    .width(min: 180, ideal: 280)

                    TableColumn("艺术家", value: \.artist) { row in
                        Text(row.artist.isEmpty ? "未知艺术家" : row.artist)
                            .foregroundStyle(row.artist.isEmpty ? .secondary : .primary)
                            .lineLimit(1)
                    }
                    .width(min: 120, ideal: 180)

                    TableColumn("专辑", value: \.album) { row in
                        Text(row.album.isEmpty ? "—" : row.album)
                            .foregroundStyle(row.album.isEmpty ? .secondary : .primary)
                            .lineLimit(1)
                    }
                    .width(min: 120, ideal: 200)

                    TableColumn("格式") { row in
                        Text(row.fileExtension.uppercased())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .width(56)

                    TableColumn("时长", value: \.duration) { row in
                        Text(row.formattedDuration)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .width(64)
                }
                .contextMenu(forSelectionType: TrackRow.ID.self) { ids in
                    if let firstId = ids.first,
                       let index = store.trackRows.firstIndex(where: { $0.id == firstId }) {
                        let row = store.trackRows[index]
                        Button("播放") {
                            coordinator.playAll(store.trackRows, startingAt: index)
                        }
                        Button("添加到播放队列") {
                            coordinator.enqueue(row)
                        }
                        if !store.playlists.isEmpty {
                            Menu("添加到播放列表") {
                                ForEach(store.playlists) { playlist in
                                    Button(playlist.name) {
                                        store.addTrack(row.id, toPlaylist: playlist.id)
                                    }
                                }
                            }
                        }
                        Divider()
                        Button("曲目详情 / 编辑标签与波形…") {
                            inspectingTrack = row
                        }
                        Button("在 Finder 中显示") {
                            revealInFinder(path: row.fullPath)
                        }
                    }
                } primaryAction: { ids in
                    if let firstId = ids.first,
                       let index = store.trackRows.firstIndex(where: { $0.id == firstId }) {
                        coordinator.playAll(store.trackRows, startingAt: index)
                    }
                }
                .onChange(of: sortOrder) { _, newOrder in
                    store.updateSortOrder(mapSortOrder(newOrder))
                }
            }
        }
        .navigationTitle("所有歌曲")
        .sheet(item: $inspectingTrack) { track in
            TrackDetailSheet(track: track, store: store)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("搜索歌名、艺术家或专辑（支持繁简中文）…", text: Binding(
                    get: { store.searchQuery },
                    set: { store.updateSearchQuery($0) }
                ))
                .textFieldStyle(.plain)

                if !store.searchQuery.isEmpty {
                    Button {
                        store.updateSearchQuery("")
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            Text("\(store.trackRows.count) 首")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()

            Button {
                coordinator.playAll(store.trackRows, startingAt: 0)
            } label: {
                Label("播放全部", systemImage: "play.fill")
            }
            .disabled(store.trackRows.isEmpty)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func mapSortOrder(_ comparators: [KeyPathComparator<TrackRow>]) -> TrackSortOrder {
        guard let first = comparators.first else { return .dateAddedDesc }
        let asc = first.order == .forward
        switch first.keyPath {
        case \TrackRow.title:
            return asc ? .titleAsc : .titleDesc
        case \TrackRow.artist:
            return asc ? .artistAsc : .artistDesc
        case \TrackRow.album:
            return asc ? .albumAsc : .albumDesc
        case \TrackRow.duration:
            return asc ? .durationAsc : .durationDesc
        default:
            return .dateAddedDesc
        }
    }

    private func revealInFinder(path: String) {
        let url = URL(fileURLWithPath: path)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
