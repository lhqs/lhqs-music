import Core
import SwiftUI

public struct FoldersView: View {
    @Bindable var store: LibraryStore
    @Bindable var coordinator: PlayerCoordinator
    @State private var selectedNode: FolderNode?
    @State private var inspectingTrack: TrackRow?

    public init(store: LibraryStore, coordinator: PlayerCoordinator) {
        self.store = store
        self.coordinator = coordinator
    }

    public var body: some View {
        Group {
            if store.folderNodes.isEmpty && (store.isSecondaryLoading || store.isScanning) {
                SplitListSkeletonView(showAvatar: false)
            } else if store.folderNodes.isEmpty {
                ContentUnavailableView(
                    "暂无文件夹",
                    systemImage: "folder",
                    description: Text("请先在「设置」中添加并扫描音乐目录。")
                )
            } else {
                HSplitView {
                    List(store.folderNodes, children: \.children, selection: $selectedNode) { node in
                        Label(node.name, systemImage: "folder.fill")
                            .tag(node)
                    }
                    .frame(minWidth: 220, idealWidth: 260, maxWidth: 340, maxHeight: .infinity)

                    folderDetail
                        .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("文件夹")
        .onAppear {
            if selectedNode == nil {
                selectedNode = store.folderNodes.first
            }
        }
        .onChange(of: store.folderNodes) { _, newNodes in
            if selectedNode == nil {
                selectedNode = newNodes.first
            }
        }
        .sheet(item: $inspectingTrack) { track in
            TrackDetailSheet(track: track, store: store)
        }
    }

    @ViewBuilder
    private var folderDetail: some View {
        if let node = selectedNode {
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(node.name)
                            .font(.title3)
                            .fontWeight(.semibold)
                        Text(node.id)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button {
                        coordinator.playAll(node.tracks, startingAt: 0)
                    } label: {
                        Label("播放当前目录", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(node.tracks.isEmpty)
                }
                .padding(14)
                .background(.bar)

                Divider()

                if node.tracks.isEmpty {
                    ContentUnavailableView(
                        "当前目录无直接音频文件",
                        systemImage: "folder",
                        description: Text("请展开左侧子目录查看歌曲。")
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(node.tracks.enumerated()), id: \.element.id) { index, row in
                                TrackListRow(
                                    track: row,
                                    isPlaying: coordinator.playback.currentTrack?.id == row.id,
                                    artworkCache: store.artworkCache,
                                    playlists: store.playlists,
                                    onPlay: { coordinator.playAll(node.tracks, startingAt: index) },
                                    onEnqueue: { coordinator.enqueue(row) },
                                    onAddToPlaylist: { store.addTrack(row.id, toPlaylist: $0) },
                                    onInspect: { inspectingTrack = row }
                                )
                            }
                        }
                        .padding(10)
                    }
                }
            }
        } else {
            ContentUnavailableView("选择一个文件夹", systemImage: "folder")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
