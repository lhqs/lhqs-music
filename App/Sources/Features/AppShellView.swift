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
    @State private var showImmersivePlayer = false

    public init(store: LibraryStore, coordinator: PlayerCoordinator = PlayerCoordinator()) {
        _store = State(initialValue: store)
        _coordinator = State(initialValue: coordinator)
    }

    public var body: some View {
        ZStack {
            VStack(spacing: 0) {
                NavigationSplitView {
                VStack(spacing: 0) {
                    List(selection: $selectedItem) {
                        Section("音乐库") {
                            sidebarRow(.allTracks)
                            sidebarRow(.albums)
                            sidebarRow(.artists)
                            sidebarRow(.folders)
                        }

                        Section("精选与记录") {
                            sidebarRow(.playlists)
                            sidebarRow(.recent)
                            sidebarRow(.cue)
                        }

                        Section("管理") {
                            sidebarRow(.issues)
                            sidebarRow(.settings)
                        }
                    }
                    .listStyle(.sidebar)

                    if store.isScanning, let progress = store.scanProgress {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.mini)
                                Text("正在扫描曲库…")
                                    .font(.caption2)
                                    .fontWeight(.medium)
                                Spacer()
                                if progress.discoveredCount > 0 {
                                    Text("\(progress.processedCount)/\(progress.discoveredCount)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                            }
                            if progress.discoveredCount > 0 {
                                ProgressView(
                                    value: Double(progress.processedCount),
                                    total: Double(max(progress.discoveredCount, 1))
                                )
                                .controlSize(.mini)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.primary.opacity(0.04))
                    }
                }
                .navigationSplitViewColumnWidth(min: 190, ideal: 215, max: 260)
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
            .navigationSplitViewStyle(.balanced)

            Divider()

            PlayerBarView(
                coordinator: coordinator,
                artworkCache: store.artworkCache,
                onOpenImmersive: {
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.88)) {
                        showImmersivePlayer = true
                    }
                }
            )
        }

        if showImmersivePlayer {
            ImmersiveNowPlayingView(
                coordinator: coordinator,
                artworkCache: store.artworkCache,
                onClose: {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) {
                        showImmersivePlayer = false
                    }
                }
            )
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .zIndex(10)
        }
        }
        .frame(minWidth: 980, minHeight: 660)
        .modifier(ImmersiveToolbarModifier(isHidden: showImmersivePlayer))
    }

    private struct ImmersiveToolbarModifier: ViewModifier {
        let isHidden: Bool

        func body(content: Content) -> some View {
            if #available(macOS 15.0, *) {
                content.toolbar(isHidden ? .hidden : .visible, for: .windowToolbar)
            } else {
                content
            }
        }
    }

    @ViewBuilder
    private func sidebarRow(_ item: SidebarItem) -> some View {
        NavigationLink(value: item) {
            HStack {
                Label(item.rawValue, systemImage: item.systemImage)
                Spacer()
                if item == .allTracks && store.trackCount > 0 {
                    Text("\(store.trackCount)")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.secondary.opacity(0.12)))
                } else if item == .issues && store.issueCount > 0 {
                    Text("\(store.issueCount)")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.orange.opacity(0.14)))
                }
            }
        }
    }
}
