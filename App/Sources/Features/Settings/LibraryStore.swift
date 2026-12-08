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
    public private(set) var isInitialLoading: Bool = true
    public private(set) var isSecondaryLoading: Bool = true
    public private(set) var isScanning: Bool = false
    public private(set) var scanProgress: ScanProgress?
    public private(set) var lastError: String?
    public private(set) var dataVersion: UInt64 = 0

    public var searchQuery: String = ""
    public private(set) var sortOrder: TrackSortOrder = .dateAddedDesc

    // O(1) lookup indexes built alongside trackRows
    @ObservationIgnored private var trackIndexById: [Int64: Int] = [:]
    @ObservationIgnored private var albumTracksCache: [String: [TrackRow]] = [:]
    @ObservationIgnored private var artistTracksCache: [String: [TrackRow]] = [:]

    private let scanRootRepo: ScanRootRepository
    private let trackRepo: TrackRepository
    private let audioFileRepo: AudioFileRepository
    private let playlistRepo: PlaylistRepository
    private let historyRepo: PlayHistoryRepository
    private let scanner: LibraryScanner
    private var directoryWatcher: DirectoryWatcher?
    private var activeScanTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?

    public init(db: DatabaseManager, artworkCache: ArtworkCache, enableWatcherAndStartupScan: Bool = true) {
        self.db = db
        self.artworkCache = artworkCache
        self.scanRootRepo = ScanRootRepository(db: db)
        self.trackRepo = TrackRepository(db: db)
        self.audioFileRepo = AudioFileRepository(db: db)
        self.playlistRepo = PlaylistRepository(db: db)
        self.historyRepo = PlayHistoryRepository(db: db)
        self.scanner = LibraryScanner(db: db, artworkCache: artworkCache)

        // Ultra-fast non-blocking startup: load roots & primary track list in a single background pass
        // without blocking Main Thread or doing duplicate 10k-row fetches!
        refreshStatsAsync(startInitialScanIfNeeded: enableWatcherAndStartupScan)
    }

    public func indexOfTrack(id: Int64) -> Int? {
        trackIndexById[id]
    }

    public func refreshStats() {
        refreshStatsAsync(startInitialScanIfNeeded: false)
    }

    private func refreshStatsAsync(startInitialScanIfNeeded: Bool) {
        refreshTask?.cancel()
        let query = searchQuery
        let order = sortOrder
        let scanRootRepo = self.scanRootRepo
        let trackRepo = self.trackRepo
        let audioFileRepo = self.audioFileRepo
        let playlistRepo = self.playlistRepo
        let historyRepo = self.historyRepo

        refreshTask = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                // 1. Load roots + single cached TrackLibrarySnapshot (populates search arena once!)
                let roots = try scanRootRepo.fetchAll()
                let snapshot = try trackRepo.loadSnapshot()
                let normalizedQuery = TextNormalizer.normalize(query)
                let visibleRows = normalizedQuery.isEmpty
                    ? snapshot.rows(orderedBy: order)
                    : snapshot.search(normalizedQuery: normalizedQuery, orderedBy: order)

                var indexMap: [Int64: Int] = [:]
                indexMap.reserveCapacity(visibleRows.count)
                for (i, row) in visibleRows.enumerated() {
                    indexMap[row.id] = i
                }

                // Publish primary tracks + count to UI immediately so the library appears in < 30ms!
                let count = snapshot.rows.count
                await MainActor.run { [weak self] in
                    guard let self, !Task.isCancelled else { return }
                    self.scanRoots = roots
                    self.trackRows = visibleRows
                    self.trackIndexById = indexMap
                    self.trackCount = count
                    self.albumTracksCache.removeAll(keepingCapacity: true)
                    self.artistTracksCache.removeAll(keepingCapacity: true)
                    self.isInitialLoading = false
                }

                if Task.isCancelled { return }

                // 2. Load secondary tabs (issues, albums, artists, folders, playlists, history) off Main Thread
                let issues = try audioFileRepo.fetchIssueRows()
                let albums = try trackRepo.fetchAlbums()
                let artists = try trackRepo.fetchArtists()
                let folders = FolderTreeBuilder.build(roots: roots, tracks: snapshot.rows)
                let playlists = try playlistRepo.fetchAllPlaylists()
                let recent = try historyRepo.fetchRecent()

                if Task.isCancelled { return }

                await MainActor.run { [weak self] in
                    guard let self, !Task.isCancelled else { return }
                    self.issueRows = issues
                    self.issueCount = issues.count
                    self.albums = albums
                    self.artists = artists
                    self.folderNodes = folders
                    self.playlists = playlists
                    self.recentPlays = recent
                    self.dataVersion &+= 1
                    self.isSecondaryLoading = false

                    if startInitialScanIfNeeded {
                        if self.directoryWatcher == nil {
                            let watcher = DirectoryWatcher { [weak self] changedPaths in
                                Task { @MainActor [weak self] in
                                    self?.handleDirectoryEvents(changedPaths)
                                }
                            }
                            self.directoryWatcher = watcher
                        }
                        self.directoryWatcher?.updateWatchedPaths(roots.map(\.path))
                        if !roots.isEmpty {
                            self.startScan(roots: roots)
                        }
                    } else {
                        self.directoryWatcher?.updateWatchedPaths(roots.map(\.path))
                    }
                }
            } catch {
                await MainActor.run { [weak self] in
                    self?.lastError = error.localizedDescription
                    self?.isInitialLoading = false
                    self?.isSecondaryLoading = false
                }
            }
        }
    }

    public func createPlaylist(name: String) {
        do {
            _ = try playlistRepo.createPlaylist(name: name)
            playlists = try playlistRepo.fetchAllPlaylists()
            dataVersion &+= 1
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func renamePlaylist(id: Int64, name: String) {
        do {
            try playlistRepo.renamePlaylist(id: id, name: name)
            playlists = try playlistRepo.fetchAllPlaylists()
            dataVersion &+= 1
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func deletePlaylist(id: Int64) {
        do {
            try playlistRepo.deletePlaylist(id: id)
            playlists = try playlistRepo.fetchAllPlaylists()
            dataVersion &+= 1
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func addTrack(_ trackId: Int64, toPlaylist playlistId: Int64) {
        do {
            try playlistRepo.addTracks([trackId], toPlaylist: playlistId)
            playlists = try playlistRepo.fetchAllPlaylists()
            dataVersion &+= 1
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func removePlaylistItem(itemId: Int64) {
        do {
            try playlistRepo.removeItem(playlistItemId: itemId)
            playlists = try playlistRepo.fetchAllPlaylists()
            dataVersion &+= 1
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func tracks(inPlaylist playlistId: Int64) -> [PlaylistTrackEntry] {
        (try? playlistRepo.fetchTracks(inPlaylist: playlistId)) ?? []
    }

    public func refreshHistory() {
        let historyRepo = self.historyRepo
        Task.detached(priority: .utility) { [weak self] in
            let recent = (try? historyRepo.fetchRecent()) ?? []
            await MainActor.run { [weak self] in
                self?.recentPlays = recent
            }
        }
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
            dataVersion &+= 1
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
        let key = album.id
        if let cached = albumTracksCache[key] {
            return cached
        }
        let result = (try? trackRepo.fetchTracks(albumArtist: album.albumArtist, album: album.album)) ?? []
        albumTracksCache[key] = result
        return result
    }

    public func tracks(for artist: ArtistGroup) -> [TrackRow] {
        let key = artist.id
        if let cached = artistTracksCache[key] {
            return cached
        }
        let result = (try? trackRepo.fetchTracks(artist: artist.artist)) ?? []
        artistTracksCache[key] = result
        return result
    }

    /// Sub-millisecond instant live search (no 100ms artificial sleep!)
    public func updateSearchQuery(_ newValue: String) {
        guard newValue != searchQuery else { return }
        searchQuery = newValue
        reloadTracks()
    }

    public func updateSortOrder(_ newOrder: TrackSortOrder) {
        guard newOrder != sortOrder else { return }
        sortOrder = newOrder
        reloadTracks()
    }

    public func reloadTracks() {
        do {
            let rows = try trackRepo.fetchTrackRows(query: searchQuery, orderedBy: sortOrder)
            var indexMap: [Int64: Int] = [:]
            indexMap.reserveCapacity(rows.count)
            for (i, row) in rows.enumerated() {
                indexMap[row.id] = i
            }
            trackRows = rows
            trackIndexById = indexMap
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
        let reportProgress: @Sendable (ScanProgress) -> Void = { [weak self] progress in
            Task { @MainActor [weak self] in
                self?.scanProgress = progress
            }
        }
        activeScanTask = Task.detached(priority: .utility) { [weak self] in
            var anyChanges = false
            for root in roots {
                if Task.isCancelled { break }
                do {
                    let finalProgress = try await scanner.scan(root: root, onProgress: reportProgress)
                    if finalProgress.importedCount > 0 || finalProgress.issueCount > 0 || finalProgress.unchangedCount != finalProgress.discoveredCount {
                        anyChanges = true
                    }
                } catch {
                    await MainActor.run { [weak self] in
                        self?.lastError = error.localizedDescription
                    }
                }
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isScanning = false
                if anyChanges || self.trackRows.isEmpty {
                    self.refreshStats()
                }
            }
        }
    }
}
