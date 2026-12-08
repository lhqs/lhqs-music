import Core
import SwiftUI

public struct FoldersView: View {
    @Bindable var store: LibraryStore
    @Bindable var coordinator: PlayerCoordinator
    @State private var selectedNode: FolderNode?

    public init(store: LibraryStore, coordinator: PlayerCoordinator) {
        self.store = store
        self.coordinator = coordinator
    }

    public var body: some View {
        Group {
            if store.folderNodes.isEmpty {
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
                    .frame(minWidth: 220, idealWidth: 260, maxWidth: 340)

                    folderDetail
                        .frame(minWidth: 360)
                }
            }
        }
        .navigationTitle("文件夹")
        .onAppear {
            if selectedNode == nil {
                selectedNode = store.folderNodes.first
            }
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
                    .disabled(node.tracks.isEmpty)
                }
                .padding(14)

                Divider()

                if node.tracks.isEmpty {
                    ContentUnavailableView(
                        "当前目录无直接音频文件",
                        systemImage: "folder",
                        description: Text("请展开左侧子目录查看歌曲。")
                    )
                } else {
                    List {
                        ForEach(Array(node.tracks.enumerated()), id: \.element.id) { index, row in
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
                                    Text(row.artist.isEmpty ? "未知艺术家" : row.artist)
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
                                coordinator.playAll(node.tracks, startingAt: index)
                            }
                        }
                    }
                    .listStyle(.inset)
                }
            }
        } else {
            ContentUnavailableView("选择一个文件夹", systemImage: "folder")
        }
    }
}
