import Core
import Foundation
import Observation

@Observable
@MainActor
public final class LibraryStore {
    public let db: DatabaseManager
    public let artworkCache: ArtworkCache

    public private(set) var scanRoots: [ScanRootRecord] = []
    public private(set) var trackRows: [TrackRow] = []
    public private(set) var issueRows: [AudioFileIssueRow] = []
    public private(set) var albums: [AlbumGroup] = []
    public private(set) var artists: [ArtistGroup] = []
    public private(set) var folderNodes: [FolderNode] = []
    public private(set) var playlists: [PlaylistSummary] = []
    public private(set) var recentPlays: [PlayHistoryEntry] = []
    public private(set) var trackCount: Int = 0
    public private(set) var issueCount: Int = 0
    public private(set) var isScanning: Bool = false
    public private(set) var scanProgress: ScanProgress?
    public private(set) var lastError: String?

    public var searchQuery: String = ""
    public private(set) var sortOrder: TrackSortOrder = .dateAddedDesc

    private let scanRootRepo: ScanRootRepository
    private let trackRepo: TrackRepository
    private let audioFileRepo: AudioFileRepository
    private let playlistRepo: PlaylistRepository
    private let historyRepo: PlayHistoryRepository
    private let scanner: LibraryScanner
    private var directoryWatcher: DirectoryWatcher?
    private var activeScanTask: Task<Void, Never>?
    private var searchDebounceTask: Task<Void, Never>?

    public init(db: DatabaseManager, artworkCache: ArtworkCache, enableWatcherAndStartupScan: Bool = true) {
        self.db = db
        self.artworkCache = artworkCache
        self.scanRootRepo = ScanRootRepository(db: db)
        self.trackRepo = TrackRepository(db: db)
        self.audioFileRepo = AudioFileRepository(db: db)
        self.playlistRepo = PlaylistRepository(db: db)
        self.historyRepo = PlayHistoryRepository(db: db)
        self.scanner = LibraryScanner(db: db, artworkCache: artworkCache)
        refreshStats()

        if enableWatcherAndStartupScan {
            let watcher = DirectoryWatcher { [weak self] changedPaths in
                Task { @MainActor [weak self] in
                    self?.handleDirectoryEvents(changedPaths)
                }
            }
            self.directoryWatcher = watcher
            watcher.updateWatchedPaths(scanRoots.map(\.path))
            if !scanRoots.isEmpty {
                rescanAll()
            }
        }
    }

    public func refreshStats() {
        do {
            scanRoots = try scanRootRepo.fetchAll()
            let allTracks = try trackRepo.fetchTrackRows(query: "", orderedBy: .titleAsc)
            trackRows = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? try trackRepo.fetchTrackRows(query: "", orderedBy: sortOrder)
                : try trackRepo.fetchTrackRows(query: searchQuery, orderedBy: sortOrder)
            issueRows = try audioFileRepo.fetchIssueRows()
            albums = try trackRepo.fetchAlbums()
            artists = try trackRepo.fetchArtists()
            folderNodes = FolderTreeBuilder.build(roots: scanRoots, tracks: allTracks)
            playlists = try playlistRepo.fetchAllPlaylists()
            recentPlays = try historyRepo.fetchRecent()
            trackCount = try trackRepo.count()
            issueCount = issueRows.count
            directoryWatcher?.updateWatchedPaths(scanRoots.map(\.path))
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func createPlaylist(name: String) {
        do {
            _ = try playlistRepo.createPlaylist(name: name)
            playlists = try playlistRepo.fetchAllPlaylists()
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func renamePlaylist(id: Int64, name: String) {
        do {
            try playlistRepo.renamePlaylist(id: id, name: name)
            playlists = try playlistRepo.fetchAllPlaylists()
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func deletePlaylist(id: Int64) {
        do {
            try playlistRepo.deletePlaylist(id: id)
            playlists = try playlistRepo.fetchAllPlaylists()
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func addTrack(_ trackId: Int64, toPlaylist playlistId: Int64) {
        do {
            try playlistRepo.addTracks([trackId], toPlaylist: playlistId)
            playlists = try playlistRepo.fetchAllPlaylists()
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func removePlaylistItem(itemId: Int64) {
        do {
            try playlistRepo.removeItem(playlistItemId: itemId)
            playlists = try playlistRepo.fetchAllPlaylists()
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func tracks(inPlaylist playlistId: Int64) -> [PlaylistTrackEntry] {
        (try? playlistRepo.fetchTracks(inPlaylist: playlistId)) ?? []
    }

    public func refreshHistory() {
        recentPlays = (try? historyRepo.fetchRecent()) ?? []
    }

    public func clearHistory() {
        do {
            try historyRepo.clearHistory()
            recentPlays = []
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func fetchTrackRecord(id: Int64) -> TrackRecord? {
        try? trackRepo.fetch(id: id)
    }

    public func fetchAudioSources(forTrackId trackId: Int64) -> [AudioFileSourceRow] {
        (try? trackRepo.fetchAudioSources(forTrackId: trackId)) ?? []
    }

    public func updateTrackMetadata(
        trackId: Int64,
        title: String,
        artist: String,
        albumArtist: String,
        album: String,
        year: Int?,
        trackNumber: Int?,
        discNumber: Int?
    ) {
        do {
            try trackRepo.updateMetadata(
                trackId: trackId,
                title: title,
                artist: artist,
                albumArtist: albumArtist,
                album: album,
                year: year,
                trackNumber: trackNumber,
                discNumber: discNumber
            )
            refreshStats()
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func mergeAllDuplicates() -> (groupsMerged: Int, tracksRemoved: Int) {
        do {
            let groups = try trackRepo.findDuplicateGroups()
            var removed = 0
            for group in groups {
                guard let primary = group.first else { continue }
                let dupIds = group.dropFirst().map(\.id)
                try trackRepo.mergeDuplicateTracks(primaryTrackId: primary.id, duplicateTrackIds: dupIds)
                removed += dupIds.count
            }
            if !groups.isEmpty {
                refreshStats()
            }
            return (groups.count, removed)
        } catch {
            lastError = error.localizedDescription
            return (0, 0)
        }
    }

    public func importM3U8(from url: URL) -> (playlistName: String, matchedCount: Int)? {
        do {
            let content = try String(contentsOf: url, encoding: .utf8)
            let paths = M3UPlaylistIO.parsePaths(from: content, baseDirectory: url.deletingLastPathComponent())
            let allTracks = try trackRepo.fetchTrackRows()

            let byFullPath = Dictionary(allTracks.map { ($0.fullPath, $0.id) }, uniquingKeysWith: { first, _ in first })
            let byFileName = Dictionary(
                allTracks.map { (URL(fileURLWithPath: $0.relativePath).lastPathComponent, $0.id) },
                uniquingKeysWith: { first, _ in first }
            )

            let matchedIds = paths.compactMap { path -> Int64? in
                if let exact = byFullPath[path] { return exact }
                let fileName = URL(fileURLWithPath: path).lastPathComponent
                return byFileName[fileName]
            }

            let name = url.deletingPathExtension().lastPathComponent
            let playlist = try playlistRepo.createPlaylist(name: name)
            if let pid = playlist.id, !matchedIds.isEmpty {
                try playlistRepo.addTracks(matchedIds, toPlaylist: pid)
            }
            playlists = try playlistRepo.fetchAllPlaylists()
            return (playlist.name, matchedIds.count)
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    public func exportM3U8(playlistId: Int64, to url: URL) {
        do {
            let entries = try playlistRepo.fetchTracks(inPlaylist: playlistId)
            let content = M3UPlaylistIO.export(tracks: entries.map(\.track))
            try content.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func handleDirectoryEvents(_ changedPaths: [String]) {
        guard !isScanning else { return }
        let affectedRoots = scanRoots.filter { root in
            changedPaths.contains { changed in
                changed == root.path || changed.hasPrefix(root.path + "/") || root.path.hasSuffix("/") && changed.hasPrefix(root.path)
            }
        }
        if !affectedRoots.isEmpty {
            startScan(roots: affectedRoots)
        }
    }

    public func tracks(for album: AlbumGroup) -> [TrackRow] {
        (try? trackRepo.fetchTracks(albumArtist: album.albumArtist, album: album.album)) ?? []
    }

    public func tracks(for artist: ArtistGroup) -> [TrackRow] {
        (try? trackRepo.fetchTracks(artist: artist.artist)) ?? []
    }

    public func updateSearchQuery(_ newValue: String) {
        searchQuery = newValue
        searchDebounceTask?.cancel()
        searchDebounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled, let self else { return }
            self.reloadTracks()
        }
    }

    public func updateSortOrder(_ newOrder: TrackSortOrder) {
        sortOrder = newOrder
        reloadTracks()
    }

    public func reloadTracks() {
        do {
            trackRows = try trackRepo.fetchTrackRows(query: searchQuery, orderedBy: sortOrder)
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func addDirectories(_ urls: [URL]) {
        var addedRoots: [ScanRootRecord] = []
        for url in urls {
            do {
                let root = try scanRootRepo.upsert(path: url.standardizedFileURL.path)
                addedRoots.append(root)
            } catch {
                lastError = error.localizedDescription
            }
        }
        refreshStats()
        if !addedRoots.isEmpty {
            startScan(roots: addedRoots)
        }
    }

    public func removeRoot(_ root: ScanRootRecord) {
        guard let id = root.id else { return }
        do {
            try scanRootRepo.delete(id: id)
            try trackRepo.deleteOrphanedTracks()
            refreshStats()
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func rescanAll() {
        refreshStats()
        startScan(roots: scanRoots)
    }

    public func scanSingle(_ root: ScanRootRecord) {
        startScan(roots: [root])
    }

    private func startScan(roots: [ScanRootRecord]) {
        guard !roots.isEmpty else { return }
        activeScanTask?.cancel()
        lastError = nil
        isScanning = true

        let scanner = self.scanner
        activeScanTask = Task { [weak self] in
            guard let self else { return }
            for root in roots {
                if Task.isCancelled { break }
                do {
                    _ = try await scanner.scan(root: root) { progress in
                        Task { @MainActor [weak self] in
                            self?.scanProgress = progress
                        }
                    }
                } catch {
                    self.lastError = error.localizedDescription
                }
            }
            self.isScanning = false
            self.refreshStats()
        }
    }
}
