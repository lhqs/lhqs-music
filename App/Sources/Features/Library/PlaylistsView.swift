import AppKit
import Core
import SwiftUI
import UniformTypeIdentifiers

public struct PlaylistsView: View {
    @Bindable var store: LibraryStore
    @Bindable var coordinator: PlayerCoordinator

    @State private var selectedPlaylistId: Int64?
    @State private var playlistEntries: [PlaylistTrackEntry] = []
    @State private var isCreating = false
    @State private var newPlaylistName = ""
    @State private var renamingPlaylist: PlaylistSummary?
    @State private var renameText = ""

    public init(store: LibraryStore, coordinator: PlayerCoordinator) {
        self.store = store
        self.coordinator = coordinator
    }

    public var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                HStack {
                    Text("播放列表")
                        .font(.headline)
                    Spacer()
                    Button {
                        importM3U8()
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .buttonStyle(.borderless)
                    .help("导入 M3U / M3U8 播放列表")

                    Button {
                        newPlaylistName = ""
                        isCreating = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.borderless)
                    .help("新建播放列表")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

                Divider()

                if store.playlists.isEmpty && store.isSecondaryLoading {
                    SkeletonContainer {
                        VStack(spacing: 8) {
                            ForEach(0..<6, id: \.self) { index in
                                HStack(spacing: 10) {
                                    SkeletonBlock(width: 18, height: 18, cornerRadius: 4)
                                    SkeletonBlock(width: index.isMultiple(of: 2) ? 120 : 90, height: 12, cornerRadius: 4)
                                    Spacer()
                                    SkeletonBlock(width: 24, height: 10, cornerRadius: 3)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                            }
                            Spacer()
                        }
                        .padding(.top, 10)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if store.playlists.isEmpty {
                    ContentUnavailableView(
                        "暂无播放列表",
                        systemImage: "music.note.list",
                        description: Text("点击右上角 + 创建播放列表。")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(store.playlists, selection: $selectedPlaylistId) { playlist in
                        HStack {
                            Label(playlist.name, systemImage: "music.note.list")
                            Spacer()
                            Text("\(playlist.trackCount)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .tag(playlist.id)
                        .contextMenu {
                            Button("重命名") {
                                renameText = playlist.name
                                renamingPlaylist = playlist
                            }
                            Button("删除", role: .destructive) {
                                store.deletePlaylist(id: playlist.id)
                                if selectedPlaylistId == playlist.id {
                                    selectedPlaylistId = store.playlists.first?.id
                                }
                            }
                        }
                    }
                    .listStyle(.sidebar)
                }
            }
            .frame(minWidth: 220, idealWidth: 250, maxWidth: 320, maxHeight: .infinity)

            playlistDetail
                .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("播放列表")
        .onAppear {
            if selectedPlaylistId == nil {
                selectedPlaylistId = store.playlists.first?.id
            }
            reloadSelectedPlaylist()
        }
        .onChange(of: selectedPlaylistId) { _, _ in
            reloadSelectedPlaylist()
        }
        .onChange(of: store.dataVersion) { _, _ in
            reloadSelectedPlaylist()
        }
        .alert("新建播放列表", isPresented: $isCreating) {
            TextField("列表名称", text: $newPlaylistName)
            Button("取消", role: .cancel) {}
            Button("创建") {
                store.createPlaylist(name: newPlaylistName)
                selectedPlaylistId = store.playlists.first?.id
            }
        }
        .alert("重命名播放列表", isPresented: Binding(
            get: { renamingPlaylist != nil },
            set: { if !$0 { renamingPlaylist = nil } }
        )) {
            TextField("列表名称", text: $renameText)
            Button("取消", role: .cancel) { renamingPlaylist = nil }
            Button("保存") {
                if let p = renamingPlaylist {
                    store.renamePlaylist(id: p.id, name: renameText)
                }
                renamingPlaylist = nil
            }
        }
    }

    @ViewBuilder
    private var playlistDetail: some View {
        if let pid = selectedPlaylistId,
           let summary = store.playlists.first(where: { $0.id == pid }) {
            let entries = playlistEntries
            let tracks = entries.map(\.track)
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(summary.name)
                            .font(.title3)
                            .fontWeight(.semibold)
                        Text("\(entries.count) 首歌曲")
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
                    .disabled(entries.isEmpty)

                    Button {
                        exportM3U8(playlistId: pid, defaultName: summary.name)
                    } label: {
                        Label("导出 M3U8", systemImage: "square.and.arrow.up")
                    }
                    .disabled(entries.isEmpty)
                }
                .padding(14)
                .background(.bar)

                Divider()

                if entries.isEmpty {
                    ContentUnavailableView(
                        "播放列表为空",
                        systemImage: "music.note",
                        description: Text("在「所有歌曲」中右键任意歌曲即可添加到此播放列表。")
                    )
                } else {
                    List {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            let isPlaying = coordinator.playback.currentTrack?.id == entry.track.id
                            HStack(spacing: 10) {
                                ArtworkThumbnailView(
                                    artworkHash: entry.track.artworkHash,
                                    artworkCache: store.artworkCache,
                                    size: 28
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
                                Text(entry.track.formattedDuration)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                Button {
                                    store.removePlaylistItem(itemId: entry.itemId)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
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
        } else {
            ContentUnavailableView("选择或创建一个播放列表", systemImage: "music.note.list")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func reloadSelectedPlaylist() {
        if let pid = selectedPlaylistId {
            playlistEntries = store.tracks(inPlaylist: pid)
        } else {
            playlistEntries = []
        }
    }

    private func importM3U8() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [
            UTType(filenameExtension: "m3u8") ?? .plainText,
            UTType(filenameExtension: "m3u") ?? .plainText
        ]
        if panel.runModal() == .OK, let url = panel.url {
            _ = store.importM3U8(from: url)
            selectedPlaylistId = store.playlists.first?.id
        }
    }

    private func exportM3U8(playlistId: Int64, defaultName: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "m3u8") ?? .plainText]
        panel.nameFieldStringValue = "\(defaultName).m3u8"
        if panel.runModal() == .OK, let url = panel.url {
            store.exportM3U8(playlistId: playlistId, to: url)
        }
    }
}
