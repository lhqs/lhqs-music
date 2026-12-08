import Foundation
import GRDB
import os

public final class DatabaseManager: Sendable {
    public let writer: any DatabaseWriter
    private static let latestSchemaVersion = 3

    private struct CacheState {
        var revision: UInt64 = 1
        var snapshot: TrackLibrarySnapshot?
    }

    private let cacheState = OSAllocatedUnfairLock(initialState: CacheState())

    public init(databaseURL: URL) throws {
        var config = Configuration()
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA foreign_keys = ON")
            try db.execute(sql: "PRAGMA temp_store = MEMORY")
            try db.execute(sql: "PRAGMA cache_size = -64000")
            try db.execute(sql: "PRAGMA mmap_size = 268435456")
            if !db.configuration.readonly {
                try db.execute(sql: "PRAGMA synchronous = NORMAL")
            }
        }
        let pool = try DatabasePool(path: databaseURL.path, configuration: config)
        self.writer = pool

        let currentVersion = try pool.read { db in
            try Int.fetchOne(db, sql: "PRAGMA user_version") ?? 0
        }
        if currentVersion < Self.latestSchemaVersion {
            try Self.migrator.migrate(pool)
        }
    }

    public init(inMemory: Bool = true) throws {
        var config = Configuration()
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA foreign_keys = ON")
            try db.execute(sql: "PRAGMA temp_store = MEMORY")
            try db.execute(sql: "PRAGMA cache_size = -32000")
        }
        let queue = try DatabaseQueue(configuration: config)
        self.writer = queue
        try Self.migrator.migrate(queue)
    }

    public static func makeDefault() throws -> DatabaseManager {
        let dbURL = try AppPaths.databaseURL()
        return try DatabaseManager(databaseURL: dbURL)
    }

    public func currentTrackCacheRevision() -> UInt64 {
        cacheState.withLock { $0.revision }
    }

    public func invalidateTrackCache() {
        cacheState.withLock { state in
            state.revision &+= 1
            state.snapshot = nil
        }
    }

    public func cachedTrackSnapshot() -> TrackLibrarySnapshot? {
        cacheState.withLock { state in
            guard let snap = state.snapshot, snap.revision == state.revision else {
                return nil
            }
            return snap
        }
    }

    public func storeTrackSnapshot(_ snapshot: TrackLibrarySnapshot) {
        cacheState.withLock { state in
            if snapshot.revision == state.revision {
                state.snapshot = snapshot
            }
        }
    }

    public static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1") { db in
            try db.execute(sql: """
                CREATE TABLE scan_roots (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    path TEXT NOT NULL UNIQUE,
                    bookmark_data BLOB,
                    status TEXT NOT NULL DEFAULT 'available',
                    last_scanned_at DATETIME,
                    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
                );

                CREATE TABLE tracks (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    title TEXT NOT NULL,
                    artist TEXT NOT NULL DEFAULT '',
                    album_artist TEXT NOT NULL DEFAULT '',
                    album TEXT NOT NULL DEFAULT '',
                    year INTEGER,
                    track_number INTEGER,
                    disc_number INTEGER,
                    duration REAL NOT NULL DEFAULT 0,
                    artwork_hash TEXT,
                    search_text TEXT NOT NULL DEFAULT '',
                    sort_title TEXT NOT NULL DEFAULT '',
                    date_added DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
                );

                CREATE TABLE audio_files (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    scan_root_id INTEGER NOT NULL REFERENCES scan_roots(id) ON DELETE CASCADE,
                    track_id INTEGER REFERENCES tracks(id) ON DELETE SET NULL,
                    relative_path TEXT NOT NULL,
                    file_resource_id BLOB,
                    file_size INTEGER NOT NULL,
                    modified_at DATETIME NOT NULL,
                    extension TEXT NOT NULL,
                    codec TEXT,
                    sample_rate INTEGER,
                    bit_depth INTEGER,
                    bitrate INTEGER,
                    channels INTEGER,
                    status TEXT NOT NULL DEFAULT 'ok',
                    error_message TEXT,
                    UNIQUE(scan_root_id, relative_path)
                );

                CREATE TABLE playback_state (
                    id INTEGER PRIMARY KEY CHECK (id = 1),
                    current_track_id INTEGER REFERENCES tracks(id) ON DELETE SET NULL,
                    position_seconds REAL NOT NULL DEFAULT 0,
                    volume REAL NOT NULL DEFAULT 1.0,
                    play_mode TEXT NOT NULL DEFAULT 'sequential',
                    queue_track_ids_json TEXT NOT NULL DEFAULT '[]',
                    shuffled_track_ids_json TEXT,
                    updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
                );

                CREATE INDEX idx_audio_files_root_status ON audio_files(scan_root_id, status);
                CREATE INDEX idx_audio_files_track_id ON audio_files(track_id);
                CREATE INDEX idx_tracks_search_text ON tracks(search_text);
                CREATE INDEX idx_tracks_album_group ON tracks(album_artist, album, disc_number, track_number);
                """)
        }

        migrator.registerMigration("v2") { db in
            try db.execute(sql: """
                CREATE TABLE playlists (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    name TEXT NOT NULL,
                    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
                    updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
                );

                CREATE TABLE playlist_items (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    playlist_id INTEGER NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
                    track_id INTEGER NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
                    position INTEGER NOT NULL,
                    added_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
                );

                CREATE TABLE play_history (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    track_id INTEGER NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
                    played_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
                );

                CREATE INDEX idx_playlist_items_order ON playlist_items(playlist_id, position);
                CREATE INDEX idx_play_history_played_at ON play_history(played_at DESC);
                """)
        }

        migrator.registerMigration("v3") { db in
            try db.execute(sql: """
                CREATE INDEX IF NOT EXISTS idx_tracks_date_added ON tracks(date_added DESC, id DESC);
                CREATE INDEX IF NOT EXISTS idx_tracks_sort_title ON tracks(sort_title, id);
                CREATE INDEX IF NOT EXISTS idx_tracks_artist ON tracks(artist);
                CREATE INDEX IF NOT EXISTS idx_audio_files_ok_cover
                    ON audio_files(track_id, status, scan_root_id, relative_path, extension, sample_rate);
                PRAGMA user_version = 3;
                """)
        }

        return migrator
    }
}
