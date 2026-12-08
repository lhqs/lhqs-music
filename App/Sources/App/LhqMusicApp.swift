import Core
import Features
import SwiftUI

@main
struct LhqMusicApp: App {
    private let libraryStore: LibraryStore?
    private let playerCoordinator: PlayerCoordinator?
    private let mediaRemoteController: MediaRemoteController?
    private let startupError: String?

    init() {
        do {
            let db = try DatabaseManager.makeDefault()
            let cache = try ArtworkCache.makeDefault()
            let store = LibraryStore(db: db, artworkCache: cache)
            let coordinator = PlayerCoordinator(
                historyRepo: PlayHistoryRepository(db: db),
                stateRepo: PlaybackStateRepository(db: db),
                trackRepo: TrackRepository(db: db)
            )
            let mediaRemote = MediaRemoteController(coordinator: coordinator, artworkCache: cache)
            coordinator.onHistoryRecorded = { [weak store] in
                store?.refreshHistory()
            }
            let existingOnState = coordinator.playback.onStateChanged
            coordinator.playback.onStateChanged = { [weak mediaRemote] in
                existingOnState?()
                mediaRemote?.updateNowPlaying()
            }
            coordinator.restoreLastState()
            mediaRemote.updateNowPlaying()

            self.libraryStore = store
            self.playerCoordinator = coordinator
            self.mediaRemoteController = mediaRemote
            self.startupError = nil
        } catch {
            self.libraryStore = nil
            self.playerCoordinator = nil
            self.mediaRemoteController = nil
            self.startupError = error.localizedDescription
        }
    }

    var body: some Scene {
        WindowGroup {
            if let startupError {
                ContentUnavailableView(
                    "应用初始化失败",
                    systemImage: "xmark.octagon",
                    description: Text(startupError)
                )
            } else if let libraryStore, let playerCoordinator {
                AppShellView(store: libraryStore, coordinator: playerCoordinator)
            }
        }
        .windowToolbarStyle(.unifiedCompact(showsTitle: true))
        .commands {
            if let coordinator = playerCoordinator {
                CommandMenu("播放控制") {
                    Button(coordinator.playback.status == .playing ? "暂停" : "播放") {
                        coordinator.playback.togglePlayPause()
                    }
                    .keyboardShortcut(.space, modifiers: [])

                    Button("下一首") {
                        coordinator.playNext()
                    }
                    .keyboardShortcut(.rightArrow, modifiers: .command)

                    Button("上一首") {
                        coordinator.playPrevious()
                    }
                    .keyboardShortcut(.leftArrow, modifiers: .command)

                    Divider()

                    Button("增大音量") {
                        coordinator.playback.setVolume(coordinator.playback.volume + 0.1)
                    }
                    .keyboardShortcut(.upArrow, modifiers: .command)

                    Button("减小音量") {
                        coordinator.playback.setVolume(coordinator.playback.volume - 0.1)
                    }
                    .keyboardShortcut(.downArrow, modifiers: .command)
                }
            }
        }

        MenuBarExtra(
            isInserted: .constant(libraryStore != nil && playerCoordinator != nil)
        ) {
            if let libraryStore, let playerCoordinator {
                MenuBarPlayerView(
                    coordinator: playerCoordinator,
                    artworkCache: libraryStore.artworkCache
                )
            }
        } label: {
            if let playerCoordinator {
                MenuBarStatusLabel(playback: playerCoordinator.playback)
            } else {
                Image(systemName: "music.note")
            }
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarStatusLabel: View {
    @Bindable var playback: PlaybackController
    @State private var lyrics: ParsedLyrics?
    @State private var loadedTrackId: Int64?

    var body: some View {
        let track = playback.currentTrack
        let displayText: String? = {
            if playback.status == .playing,
               let lyrics,
               lyrics.isSynced,
               let idx = lyrics.activeLineIndex(at: playback.currentTime),
               lyrics.lines.indices.contains(idx) {
                let text = lyrics.lines[idx].text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    return truncated(text, maxLength: 22)
                }
            }
            if let title = track?.title, !title.isEmpty {
                return truncated(title, maxLength: 16)
            }
            return nil
        }()

        HStack(spacing: 4) {
            Image(systemName: playback.status == .playing ? "waveform" : "music.note")
            if let displayText {
                Text(displayText)
            }
        }
        .task(id: track?.id) {
            guard let track else {
                lyrics = nil
                loadedTrackId = nil
                return
            }
            if loadedTrackId == track.id { return }
            loadedTrackId = track.id
            lyrics = await LyricsLoader.loadLyrics(for: URL(fileURLWithPath: track.fullPath))
        }
    }

    private func truncated(_ text: String, maxLength: Int) -> String {
        if text.count <= maxLength { return text }
        return String(text.prefix(maxLength - 1)) + "…"
    }
}
