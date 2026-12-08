import Foundation
import GRDB
import SQLite3

public enum TrackSortOrder: Sendable {
    case titleAsc
    case titleDesc
    case artistAsc
    case artistDesc
    case albumAsc
    case albumDesc
    case durationAsc
    case durationDesc
    case dateAddedDesc

    var sqlOrderings: [any SQLOrderingTerm] {
        switch self {
        case .titleAsc:
            [Column("sort_title").asc, Column("id").asc]
        case .titleDesc:
            [Column("sort_title").desc, Column("id").desc]
        case .artistAsc:
            [Column("artist").asc, Column("album").asc, Column("disc_number").asc, Column("track_number").asc]
        case .artistDesc:
            [Column("artist").desc, Column("album").asc]
        case .albumAsc:
            [Column("album_artist").asc, Column("album").asc, Column("disc_number").asc, Column("track_number").asc]
        case .albumDesc:
            [Column("album_artist").desc, Column("album").desc]
        case .durationAsc:
            [Column("duration").asc, Column("sort_title").asc]
        case .durationDesc:
            [Column("duration").desc, Column("sort_title").asc]
        case .dateAddedDesc:
            [Column("date_added").desc, Column("id").desc]
        }
    }

    var rawOrderSQL: String {
        switch self {
        case .titleAsc: "t.sort_title ASC, t.id ASC"
        case .titleDesc: "t.sort_title DESC, t.id DESC"
        case .artistAsc: "t.artist ASC, t.album ASC, t.disc_number ASC, t.track_number ASC"
        case .artistDesc: "t.artist DESC, t.album ASC"
        case .albumAsc: "t.album ASC, t.disc_number ASC, t.track_number ASC"
        case .albumDesc: "t.album DESC, t.disc_number ASC, t.track_number ASC"
        case .durationAsc: "t.duration ASC, t.sort_title ASC"
        case .durationDesc: "t.duration DESC, t.sort_title ASC"
        case .dateAddedDesc: "t.date_added DESC, t.id DESC"
        }
    }
}

public struct TrackRepository: Sendable {
    private let db: DatabaseManager

    public init(db: DatabaseManager) {
        self.db = db
    }

    @discardableResult
    public func insert(_ track: TrackRecord) throws -> TrackRecord {
        defer { db.invalidateTrackCache() }
        return try db.writer.write { db in
            var copy = track
            try copy.insert(db)
            return copy
        }
    }

    @discardableResult
    public func insertBatch(_ tracks: [TrackRecord]) throws -> [TrackRecord] {
        guard !tracks.isEmpty else { return [] }
        defer { db.invalidateTrackCache() }
        return try db.writer.write { db in
            let sql = """
                INSERT INTO tracks (
                    title, artist, album_artist, album,
                    year, track_number, disc_number, duration,
                    artwork_hash, search_text, sort_title, date_added
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """
            let statement = try db.makeStatement(sql: sql)
            var inserted: [TrackRecord] = []
            inserted.reserveCapacity(tracks.count)
            for var track in tracks {
                try statement.execute(arguments: [
                    track.title,
                    track.artist,
                    track.albumArtist,
                    track.album,
                    track.year,
                    track.trackNumber,
                    track.discNumber,
                    track.duration,
                    track.artworkHash,
                    track.searchText,
                    track.sortTitle,
                    track.dateAdded
                ])
                track.id = db.lastInsertedRowID
                inserted.append(track)
            }
            return inserted
        }
    }

    public func fetch(id: Int64) throws -> TrackRecord? {
        try db.writer.read { db in
            try TrackRecord.fetchOne(db, key: id)
        }
    }

    public func fetchAll(orderedBy order: TrackSortOrder = .dateAddedDesc) throws -> [TrackRecord] {
        try db.writer.read { db in
            try TrackRecord
                .order(order.sqlOrderings)
                .fetchAll(db)
        }
    }

    public func search(normalizedQuery: String, limit: Int? = nil) throws -> [TrackRecord] {
        let trimmed = normalizedQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return try fetchAll()
        }
        let escaped = trimmed
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
        let pattern = "%\(escaped)%"

        return try db.writer.read { db in
            var request = TrackRecord
                .filter(sql: "search_text LIKE ? ESCAPE '\\'", arguments: [pattern])
                .order(Column("sort_title").asc, Column("id").asc)
            if let limit {
                request = request.limit(limit)
            }
            return try request.fetchAll(db)
        }
    }

    public func count() throws -> Int {
        try db.writer.read { db in
            try TrackRecord.fetchCount(db)
        }
    }

    public func loadSnapshot() throws -> TrackLibrarySnapshot {
        if let cached = db.cachedTrackSnapshot() {
            return cached
        }
        let revision = db.currentTrackCacheRevision()
        let snapshot = try db.writer.read { db in
            try Self.buildSnapshot(from: db, revision: revision)
        }
        db.storeTrackSnapshot(snapshot)
        return snapshot
    }

    public func fetchTrackRows(
        query: String = "",
        orderedBy order: TrackSortOrder = .dateAddedDesc
    ) throws -> [TrackRow] {
        let snapshot = try loadSnapshot()
        let normalized = TextNormalizer.normalize(query)
        if normalized.isEmpty {
            return snapshot.rows(orderedBy: order)
        }
        return snapshot.search(normalizedQuery: normalized, orderedBy: order)
    }

    public func fetchTrackRows(ids: [Int64]) throws -> [TrackRow] {
        guard !ids.isEmpty else { return [] }
        if let cached = db.cachedTrackSnapshot() {
            var byId: [Int64: TrackRow] = [:]
            byId.reserveCapacity(cached.rows.count)
            for row in cached.rows {
                byId[row.id] = row
            }
            return ids.compactMap { byId[$0] }
        }

        let uniqueIds = Array(Set(ids))
        let placeholders = Array(repeating: "?", count: uniqueIds.count).joined(separator: ",")
        let sql = """
            SELECT
                t.id,
                t.title,
                t.artist,
                t.album,
                t.duration,
                t.artwork_hash,
                (julianday(t.date_added) - 2440587.5) * 86400.0,
                sr.path,
                af.relative_path,
                af.extension,
                af.sample_rate
            FROM tracks t
            INNER JOIN audio_files af ON af.track_id = t.id AND af.status = 'ok'
            INNER JOIN scan_roots sr ON sr.id = af.scan_root_id
            WHERE t.id IN (\(placeholders))
            """
        let fetchedById: [Int64: TrackRow] = try db.writer.read { db in
            let stmt = try db.makeStatement(sql: sql)
            stmt.arguments = StatementArguments(uniqueIds)
            let rawStmt = stmt.sqliteStatement
            var map: [Int64: TrackRow] = [:]
            map.reserveCapacity(uniqueIds.count)
            while sqlite3_step(rawStmt) == SQLITE_ROW {
                let id = sqlite3_column_int64(rawStmt, 0)
                if map[id] != nil { continue }
                let row = TrackRow(
                    id: id,
                    title: Self.columnString(rawStmt, 1),
                    artist: Self.columnString(rawStmt, 2),
                    album: Self.columnString(rawStmt, 3),
                    duration: sqlite3_column_double(rawStmt, 4),
                    artworkHash: Self.columnOptionalString(rawStmt, 5),
                    dateAdded: Date(timeIntervalSince1970: sqlite3_column_double(rawStmt, 6)),
                    rootPath: Self.columnString(rawStmt, 7),
                    relativePath: Self.columnString(rawStmt, 8),
                    fileExtension: Self.columnString(rawStmt, 9),
                    sampleRate: Self.columnOptionalInt(rawStmt, 10)
                )
                map[id] = row
            }
            sqlite3_reset(rawStmt)
            return map
        }
        return ids.compactMap { fetchedById[$0] }
    }

    public func fetchAlbums() throws -> [AlbumGroup] {
        let sql = """
            SELECT
                t.album,
                t.album_artist,
                MAX(t.year) AS year,
                COUNT(DISTINCT t.id) AS track_count,
                SUM(t.duration) AS total_duration,
                MAX(t.artwork_hash) AS artwork_hash
            FROM tracks t
            WHERE EXISTS (
                SELECT 1 FROM audio_files af WHERE af.track_id = t.id AND af.status = 'ok'
            )
            GROUP BY t.album_artist, t.album
            ORDER BY t.album_artist ASC, t.album ASC
            """
        return try db.writer.read { db in
            try AlbumGroup.fetchAll(db, sql: sql)
        }
    }

    public func fetchTracks(albumArtist: String, album: String) throws -> [TrackRow] {
        if let snapshot = db.cachedTrackSnapshot() {
            var indices: [Int] = []
            for i in 0..<snapshot.rows.count {
                if snapshot.albumArtists[i] == albumArtist && snapshot.rows[i].album == album {
                    indices.append(i)
                }
            }
            indices.sort { a, b in
                let da = snapshot.discNumbers[a] == 0 ? 1 : snapshot.discNumbers[a]
                let dbVal = snapshot.discNumbers[b] == 0 ? 1 : snapshot.discNumbers[b]
                if da != dbVal { return da < dbVal }
                let ta = snapshot.trackNumbers[a] == 0 ? 9999 : snapshot.trackNumbers[a]
                let tb = snapshot.trackNumbers[b] == 0 ? 9999 : snapshot.trackNumbers[b]
                if ta != tb { return ta < tb }
                return snapshot.sortTitles[a] < snapshot.sortTitles[b]
            }
            return indices.map { snapshot.rows[$0] }
        }

        let sql = """
            SELECT
                t.id,
                t.title,
                t.artist,
                t.album,
                t.duration,
                t.artwork_hash,
                t.date_added,
                sr.path AS root_path,
                af.relative_path,
                af.extension,
                af.sample_rate
            FROM tracks t
            INNER JOIN audio_files af ON af.track_id = t.id AND af.status = 'ok'
            INNER JOIN scan_roots sr ON sr.id = af.scan_root_id
            WHERE t.album_artist = ? AND t.album = ?
            GROUP BY t.id
            ORDER BY COALESCE(t.disc_number, 1) ASC, COALESCE(t.track_number, 9999) ASC, t.sort_title ASC
            """
        return try db.writer.read { db in
            try TrackRow.fetchAll(db, sql: sql, arguments: [albumArtist, album])
        }
    }

    public func fetchArtists() throws -> [ArtistGroup] {
        let sql = """
            SELECT
                t.artist,
                COUNT(DISTINCT t.album) AS album_count,
                COUNT(DISTINCT t.id) AS track_count,
                MAX(t.artwork_hash) AS artwork_hash
            FROM tracks t
            WHERE EXISTS (
                SELECT 1 FROM audio_files af WHERE af.track_id = t.id AND af.status = 'ok'
            )
            GROUP BY t.artist
            ORDER BY t.artist ASC
            """
        return try db.writer.read { db in
            try ArtistGroup.fetchAll(db, sql: sql)
        }
    }

    public func fetchTracks(artist: String) throws -> [TrackRow] {
        if let snapshot = db.cachedTrackSnapshot() {
            var indices: [Int] = []
            for i in 0..<snapshot.rows.count where snapshot.rows[i].artist == artist {
                indices.append(i)
            }
            indices.sort { a, b in
                let ra = snapshot.rows[a], rb = snapshot.rows[b]
                if ra.album != rb.album { return ra.album < rb.album }
                let da = snapshot.discNumbers[a] == 0 ? 1 : snapshot.discNumbers[a]
                let dbVal = snapshot.discNumbers[b] == 0 ? 1 : snapshot.discNumbers[b]
                if da != dbVal { return da < dbVal }
                let ta = snapshot.trackNumbers[a] == 0 ? 9999 : snapshot.trackNumbers[a]
                let tb = snapshot.trackNumbers[b] == 0 ? 9999 : snapshot.trackNumbers[b]
                if ta != tb { return ta < tb }
                return snapshot.sortTitles[a] < snapshot.sortTitles[b]
            }
            return indices.map { snapshot.rows[$0] }
        }

        let sql = """
            SELECT
                t.id,
                t.title,
                t.artist,
                t.album,
                t.duration,
                t.artwork_hash,
                t.date_added,
                sr.path AS root_path,
                af.relative_path,
                af.extension,
                af.sample_rate
            FROM tracks t
            INNER JOIN audio_files af ON af.track_id = t.id AND af.status = 'ok'
            INNER JOIN scan_roots sr ON sr.id = af.scan_root_id
            WHERE t.artist = ?
            GROUP BY t.id
            ORDER BY t.album ASC, COALESCE(t.disc_number, 1) ASC, COALESCE(t.track_number, 9999) ASC, t.sort_title ASC
            """
        return try db.writer.read { db in
            try TrackRow.fetchAll(db, sql: sql, arguments: [artist])
        }
    }

    @discardableResult
    public func deleteOrphanedTracks() throws -> Int {
        defer { db.invalidateTrackCache() }
        return try db.writer.write { db in
            try db.execute(sql: """
                DELETE FROM tracks
                WHERE id NOT IN (
                    SELECT DISTINCT track_id FROM audio_files WHERE track_id IS NOT NULL
                )
                """)
            return db.changesCount
        }
    }

    public func updateMetadata(
        trackId: Int64,
        title: String,
        artist: String,
        albumArtist: String,
        album: String,
        year: Int?,
        trackNumber: Int?,
        discNumber: Int?
    ) throws {
        let finalTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !finalTitle.isEmpty else { return }
        let finalArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalAlbumArtist = albumArtist.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalAlbum = album.trimmingCharacters(in: .whitespacesAndNewlines)
        let (searchText, sortTitle) = TextNormalizer.buildSearchAndSort(
            title: finalTitle,
            artist: finalArtist,
            album: finalAlbum
        )

        defer { db.invalidateTrackCache() }
        try db.writer.write { db in
            try db.execute(
                sql: """
                    UPDATE tracks
                    SET title = ?, artist = ?, album_artist = ?, album = ?,
                        year = ?, track_number = ?, disc_number = ?,
                        search_text = ?, sort_title = ?
                    WHERE id = ?
                    """,
                arguments: [
                    finalTitle, finalArtist, finalAlbumArtist, finalAlbum,
                    year, trackNumber, discNumber,
                    searchText, sortTitle, trackId
                ]
            )
        }
    }

    public func fetchAudioSources(forTrackId trackId: Int64) throws -> [AudioFileSourceRow] {
        let sql = """
            SELECT
                af.id,
                sr.path AS root_path,
                af.relative_path,
                af.extension,
                af.codec,
                af.sample_rate,
                af.bit_depth,
                af.bitrate,
                af.channels,
                af.file_size,
                af.status
            FROM audio_files af
            INNER JOIN scan_roots sr ON sr.id = af.scan_root_id
            WHERE af.track_id = ?
            ORDER BY af.file_size DESC
            """
        return try db.writer.read { db in
            try AudioFileSourceRow.fetchAll(db, sql: sql, arguments: [trackId])
        }
    }

    public func findDuplicateGroups() throws -> [[TrackRow]] {
        let all = try fetchTrackRows(orderedBy: .titleAsc)
        var grouped: [String: [TrackRow]] = [:]
        grouped.reserveCapacity(all.count)
        for row in all {
            let key = "\(TextNormalizer.normalize(row.title))|\(TextNormalizer.normalize(row.artist))"
            grouped[key, default: []].append(row)
        }
        return grouped.values.filter { $0.count > 1 }.sorted {
            ($0.first?.title ?? "") < ($1.first?.title ?? "")
        }
    }

    public func mergeDuplicateTracks(primaryTrackId: Int64, duplicateTrackIds: [Int64]) throws {
        let dupIds = duplicateTrackIds.filter { $0 != primaryTrackId }
        guard !dupIds.isEmpty else { return }

        defer { db.invalidateTrackCache() }
        try db.writer.write { db in
            for dupId in dupIds {
                try db.execute(
                    sql: "UPDATE audio_files SET track_id = ? WHERE track_id = ?",
                    arguments: [primaryTrackId, dupId]
                )
                try db.execute(
                    sql: "UPDATE playlist_items SET track_id = ? WHERE track_id = ?",
                    arguments: [primaryTrackId, dupId]
                )
                try db.execute(
                    sql: "UPDATE play_history SET track_id = ? WHERE track_id = ?",
                    arguments: [primaryTrackId, dupId]
                )
                try db.execute(
                    sql: "DELETE FROM tracks WHERE id = ?",
                    arguments: [dupId]
                )
            }
        }
    }

    // MARK: - Fast C-API Snapshot Builder

    private static func buildSnapshot(from db: Database, revision: UInt64) throws -> TrackLibrarySnapshot {
        // 1. Load tiny scan_roots lookup map instead of joining scan_roots per row
        var rootPaths: [Int64: String] = [:]
        let rootStmt = try db.makeStatement(sql: "SELECT id, path FROM scan_roots")
        let rawRoot = rootStmt.sqliteStatement
        while sqlite3_step(rawRoot) == SQLITE_ROW {
            rootPaths[sqlite3_column_int64(rawRoot, 0)] = columnString(rawRoot, 1)
        }
        sqlite3_reset(rawRoot)

        // 2. Estimate row count for exact array reservations
        let estCount = (try? Int.fetchOne(db, sql: "SELECT COUNT(*) FROM tracks")) ?? 128

        // 3. Covering-index join ordered by (date_added DESC, id DESC) without GROUP BY temp B-tree
        let sql = """
            SELECT
                t.id,
                t.title,
                t.artist,
                t.album,
                t.album_artist,
                t.duration,
                t.artwork_hash,
                (julianday(t.date_added) - 2440587.5) * 86400.0,
                t.sort_title,
                t.search_text,
                COALESCE(t.disc_number, 0),
                COALESCE(t.track_number, 0),
                af.scan_root_id,
                af.relative_path,
                af.extension,
                af.sample_rate
            FROM tracks t
            INNER JOIN audio_files af ON af.track_id = t.id AND af.status = 'ok'
            ORDER BY t.date_added DESC, t.id DESC
            """

        let stmt = try db.makeStatement(sql: sql)
        let rawStmt = stmt.sqliteStatement

        var rows: [TrackRow] = []
        var sortTitles: [String] = []
        var albumArtists: [String] = []
        var discNumbers: [Int] = []
        var trackNumbers: [Int] = []
        var searchArena: [UInt8] = []
        var arenaOffsets: [Int32] = []

        rows.reserveCapacity(estCount)
        sortTitles.reserveCapacity(estCount)
        albumArtists.reserveCapacity(estCount)
        discNumbers.reserveCapacity(estCount)
        trackNumbers.reserveCapacity(estCount)
        searchArena.reserveCapacity(estCount * 64)
        arenaOffsets.reserveCapacity(estCount + 1)

        var lastTrackId: Int64 = Int64.min

        while sqlite3_step(rawStmt) == SQLITE_ROW {
            let id = sqlite3_column_int64(rawStmt, 0)
            // Rows are ordered by (date_added DESC, id DESC), so 1:N audio_files for the same track are adjacent
            if id == lastTrackId { continue }
            lastTrackId = id

            let rootId = sqlite3_column_int64(rawStmt, 12)
            let rootPath = rootPaths[rootId] ?? ""
            let extStr = internExtension(rawStmt, 14)

            let row = TrackRow(
                id: id,
                title: columnString(rawStmt, 1),
                artist: columnString(rawStmt, 2),
                album: columnString(rawStmt, 3),
                duration: sqlite3_column_double(rawStmt, 5),
                artworkHash: columnOptionalString(rawStmt, 6),
                dateAdded: Date(timeIntervalSince1970: sqlite3_column_double(rawStmt, 7)),
                rootPath: rootPath,
                relativePath: columnString(rawStmt, 13),
                fileExtension: extStr,
                sampleRate: columnOptionalInt(rawStmt, 15)
            )
            rows.append(row)
            albumArtists.append(columnString(rawStmt, 4))
            sortTitles.append(columnString(rawStmt, 8))
            discNumbers.append(Int(sqlite3_column_int(rawStmt, 10)))
            trackNumbers.append(Int(sqlite3_column_int(rawStmt, 11)))

            arenaOffsets.append(Int32(searchArena.count))
            if let textPtr = sqlite3_column_text(rawStmt, 9) {
                let byteLen = Int(sqlite3_column_bytes(rawStmt, 9))
                if byteLen > 0 {
                    searchArena.append(contentsOf: UnsafeBufferPointer(start: textPtr, count: byteLen))
                }
            }
            searchArena.append(0)
        }
        sqlite3_reset(rawStmt)

        arenaOffsets.append(Int32(searchArena.count))

        return TrackLibrarySnapshot(
            revision: revision,
            rows: rows,
            sortTitles: sortTitles,
            albumArtists: albumArtists,
            discNumbers: discNumbers,
            trackNumbers: trackNumbers,
            searchArena: searchArena,
            arenaOffsets: arenaOffsets
        )
    }

    @inline(__always)
    private static func internExtension(_ stmt: OpaquePointer, _ index: Int32) -> String {
        guard let ptr = sqlite3_column_text(stmt, index) else { return "" }
        let len = Int(sqlite3_column_bytes(stmt, index))
        if len == 3 {
            if ptr[0] == 0x6D && ptr[1] == 0x70 && ptr[2] == 0x33 { return "mp3" }
            if ptr[0] == 0x6D && ptr[1] == 0x34 && ptr[2] == 0x61 { return "m4a" }
            if ptr[0] == 0x77 && ptr[1] == 0x61 && ptr[2] == 0x76 { return "wav" }
            if ptr[0] == 0x61 && ptr[1] == 0x61 && ptr[2] == 0x63 { return "aac" }
            if ptr[0] == 0x63 && ptr[1] == 0x61 && ptr[2] == 0x66 { return "caf" }
            if ptr[0] == 0x61 && ptr[1] == 0x69 && ptr[2] == 0x66 { return "aif" }
        } else if len == 4 {
            if ptr[0] == 0x66 && ptr[1] == 0x6C && ptr[2] == 0x61 && ptr[3] == 0x63 { return "flac" }
            if ptr[0] == 0x61 && ptr[1] == 0x6C && ptr[2] == 0x61 && ptr[3] == 0x63 { return "alac" }
            if ptr[0] == 0x61 && ptr[1] == 0x69 && ptr[2] == 0x66 && ptr[3] == 0x66 { return "aiff" }
        }
        return String(decoding: UnsafeBufferPointer(start: ptr, count: len), as: UTF8.self)
    }

    @inline(__always)
    private static func columnString(_ stmt: OpaquePointer, _ index: Int32) -> String {
        guard let ptr = sqlite3_column_text(stmt, index) else { return "" }
        let len = Int(sqlite3_column_bytes(stmt, index))
        guard len > 0 else { return "" }
        return String(decoding: UnsafeBufferPointer(start: ptr, count: len), as: UTF8.self)
    }

    @inline(__always)
    private static func columnOptionalString(_ stmt: OpaquePointer, _ index: Int32) -> String? {
        if sqlite3_column_type(stmt, index) == SQLITE_NULL { return nil }
        return columnString(stmt, index)
    }

    @inline(__always)
    private static func columnOptionalInt(_ stmt: OpaquePointer, _ index: Int32) -> Int? {
        if sqlite3_column_type(stmt, index) == SQLITE_NULL { return nil }
        return Int(sqlite3_column_int64(stmt, index))
    }
}
