import Foundation
import GRDB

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
        try db.writer.write { db in
            var copy = track
            try copy.insert(db)
            return copy
        }
    }

    @discardableResult
    public func insertBatch(_ tracks: [TrackRecord]) throws -> [TrackRecord] {
        guard !tracks.isEmpty else { return [] }
        return try db.writer.write { db in
            var inserted: [TrackRecord] = []
            inserted.reserveCapacity(tracks.count)
            for var track in tracks {
                try track.insert(db)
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

    public func fetchTrackRows(
        query: String = "",
        orderedBy order: TrackSortOrder = .dateAddedDesc
    ) throws -> [TrackRow] {
        let normalized = TextNormalizer.normalize(query)

        var sql = """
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
            """
        var arguments: StatementArguments = []

        if !normalized.isEmpty {
            let escaped = normalized
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "%", with: "\\%")
                .replacingOccurrences(of: "_", with: "\\_")
            sql += " WHERE t.search_text LIKE ? ESCAPE '\\'"
            arguments = ["%\(escaped)%"]
        }

        sql += " GROUP BY t.id ORDER BY \(order.rawOrderSQL)"

        return try db.writer.read { db in
            try TrackRow.fetchAll(db, sql: sql, arguments: arguments)
        }
    }

    public func fetchAlbums() throws -> [AlbumGroup] {
        let sql = """
            SELECT
                t.album,
                t.album_artist,
                MAX(t.year) AS year,
                COUNT(*) AS track_count,
                SUM(t.duration) AS total_duration,
                MAX(t.artwork_hash) AS artwork_hash
            FROM tracks t
            INNER JOIN audio_files af ON af.track_id = t.id AND af.status = 'ok'
            GROUP BY t.album_artist, t.album
            ORDER BY t.album_artist ASC, t.album ASC
            """
        return try db.writer.read { db in
            try AlbumGroup.fetchAll(db, sql: sql)
        }
    }

    public func fetchTracks(albumArtist: String, album: String) throws -> [TrackRow] {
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
                COUNT(*) AS track_count,
                MAX(t.artwork_hash) AS artwork_hash
            FROM tracks t
            INNER JOIN audio_files af ON af.track_id = t.id AND af.status = 'ok'
            GROUP BY t.artist
            ORDER BY t.artist ASC
            """
        return try db.writer.read { db in
            try ArtistGroup.fetchAll(db, sql: sql)
        }
    }

    public func fetchTracks(artist: String) throws -> [TrackRow] {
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
            ORDER BY t.album ASC, COALESCE(t.disc_number, 1) ASC, COALESCE(t.track_number, 9999) ASC, t.sort_title ASC
            """
        return try db.writer.read { db in
            try TrackRow.fetchAll(db, sql: sql, arguments: [artist])
        }
    }

    @discardableResult
    public func deleteOrphanedTracks() throws -> Int {
        try db.writer.write { db in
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
        let searchText = TextNormalizer.buildSearchText(
            title: finalTitle,
            artist: finalArtist,
            album: finalAlbum
        )
        let sortTitle = TextNormalizer.buildSortTitle(finalTitle)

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
}
