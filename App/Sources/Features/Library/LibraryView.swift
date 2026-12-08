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

            if store.trackRows.isEmpty && (store.isInitialLoading || (store.isScanning && store.searchQuery.isEmpty)) {
                TrackTableSkeletonView()
            } else if store.trackRows.isEmpty {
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
                        HStack(spacing: 10) {
                            ZStack {
                                ArtworkThumbnailView(
                                    artworkHash: row.artworkHash,
                                    artworkCache: store.artworkCache,
                                    size: 30,
                                    cornerRadius: 6
                                )
                                if isPlaying {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color.black.opacity(0.45))
                                    Image(systemName: "speaker.wave.2.fill")
                                        .font(.caption2)
                                        .foregroundStyle(.white)
                                }
                            }
                            .frame(width: 30, height: 30)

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
                        FormatBadge(row.fileExtension)
                    }
                    .width(64)

                    TableColumn("时长", value: \.duration) { row in
                        Text(row.formattedDuration)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .width(56)

                    TableColumn("操作") { row in
                        let isCurrent = coordinator.playback.currentTrack?.id == row.id
                        let isPlaying = isCurrent && coordinator.playback.status == .playing
                        HStack(spacing: 8) {
                            Button {
                                if isCurrent {
                                    coordinator.playback.togglePlayPause()
                                } else if let index = store.indexOfTrack(id: row.id) {
                                    coordinator.playAll(store.trackRows, startingAt: index)
                                }
                            } label: {
                                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                    .font(.caption)
                                    .foregroundStyle(isCurrent ? Color.accentColor : .primary)
                                    .frame(width: 22, height: 22)
                                    .background(
                                        Circle()
                                            .fill(isCurrent ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.06))
                                    )
                            }
                            .buttonStyle(.plain)
                            .help(isPlaying ? "暂停" : "播放")

                            Button {
                                coordinator.enqueue(row)
                            } label: {
                                Image(systemName: "text.badge.plus")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 22, height: 22)
                            }
                            .buttonStyle(.plain)
                            .help("添加到播放队列")

                            Menu {
                                if !store.playlists.isEmpty {
                                    Menu("添加到播放列表") {
                                        ForEach(store.playlists) { playlist in
                                            Button(playlist.name) {
                                                store.addTrack(row.id, toPlaylist: playlist.id)
                                            }
                                        }
                                    }
                                }
                                Button("曲目详情 / 编辑标签与波形…") {
                                    inspectingTrack = row
                                }
                                Button("在 Finder 中显示") {
                                    revealInFinder(path: row.fullPath)
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 22, height: 22)
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .frame(width: 22)
                            .help("更多操作")
                        }
                    }
                    .width(92)
                }
                .contextMenu(forSelectionType: TrackRow.ID.self) { ids in
                    if let firstId = ids.first,
                       let index = store.indexOfTrack(id: firstId) {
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
                       let index = store.indexOfTrack(id: firstId) {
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
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("搜索歌名、艺术家或专辑（支持繁简中文、拼音）…", text: Binding(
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
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )

            Text("\(store.trackRows.count) 首")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()

            Button {
                coordinator.playAll(store.trackRows, startingAt: 0)
            } label: {
                Label("播放全部", systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .disabled(store.trackRows.isEmpty)

            Button {
                if coordinator.queue.playMode != .shuffle {
                    coordinator.queue.setPlayMode(.shuffle)
                }
                let startIndex = store.trackRows.isEmpty ? 0 : Int.random(in: 0..<store.trackRows.count)
                coordinator.playAll(store.trackRows, startingAt: startIndex)
            } label: {
                Label("随机", systemImage: "shuffle")
            }
            .disabled(store.trackRows.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(.bar)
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
