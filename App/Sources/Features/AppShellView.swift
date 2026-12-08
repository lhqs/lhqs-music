import Core
import SwiftUI

public enum SidebarItem: String, Hashable, CaseIterable, Identifiable {
    case allTracks = "所有歌曲"
    case albums = "专辑"
    case artists = "艺术家"
    case folders = "文件夹"
    case playlists = "播放列表"
    case recent = "最近播放"
    case cue = "CUE 分轨"
    case issues = "异常 / 未支持文件"
    case settings = "设置"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .allTracks: "music.note.list"
        case .albums: "square.stack"
        case .artists: "music.mic"
        case .folders: "folder"
        case .playlists: "list.star"
        case .recent: "clock"
        case .cue: "opticaldisc"
        case .issues: "exclamationmark.triangle"
        case .settings: "gearshape"
        }
    }
}

public struct AppShellView: View {
    @State private var selectedItem: SidebarItem? = .allTracks
    @State private var store: LibraryStore
    @State private var coordinator: PlayerCoordinator

    public init(store: LibraryStore, coordinator: PlayerCoordinator = PlayerCoordinator()) {
        _store = State(initialValue: store)
        _coordinator = State(initialValue: coordinator)
    }

    public var body: some View {
        VStack(spacing: 0) {
            NavigationSplitView {
                List(SidebarItem.allCases, selection: $selectedItem) { item in
                    NavigationLink(value: item) {
                        HStack {
                            Label(item.rawValue, systemImage: item.systemImage)
                            Spacer()
                            if item == .allTracks && store.trackCount > 0 {
                                Text("\(store.trackCount)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else if item == .issues && store.issueCount > 0 {
                                Text("\(store.issueCount)")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
                .navigationTitle("lhqs-music")
            } detail: {
                switch selectedItem ?? .allTracks {
                case .allTracks:
                    LibraryView(store: store, coordinator: coordinator)
                case .albums:
                    AlbumsView(store: store, coordinator: coordinator)
                case .artists:
                    ArtistsView(store: store, coordinator: coordinator)
                case .folders:
                    FoldersView(store: store, coordinator: coordinator)
                case .playlists:
                    PlaylistsView(store: store, coordinator: coordinator)
                case .recent:
                    RecentPlaysView(store: store, coordinator: coordinator)
                case .cue:
                    CueView(store: store, coordinator: coordinator)
                case .issues:
                    IssuesView(store: store)
                case .settings:
                    SettingsView(store: store, coordinator: coordinator)
                }
            }

            Divider()

            PlayerBarView(coordinator: coordinator, artworkCache: store.artworkCache)
        }
        .frame(minWidth: 960, minHeight: 640)
    }
}
