import Foundation
import GRDB

public struct PlaylistRepository: Sendable {
    private let db: DatabaseManager

    public init(db: DatabaseManager) {
        self.db = db
    }

    @discardableResult
    public func createPlaylist(name: String) throws -> PlaylistRecord {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "新建播放列表" : trimmed
        return try db.writer.write { db in
            var record = PlaylistRecord(name: finalName)
            try record.insert(db)
            return record
        }
    }

    public func renamePlaylist(id: Int64, name: String) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try db.writer.write { db in
            try db.execute(
                sql: "UPDATE playlists SET name = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?",
                arguments: [trimmed, id]
            )
        }
    }

    public func deletePlaylist(id: Int64) throws {
        try db.writer.write { db in
            _ = try PlaylistRecord.deleteOne(db, key: id)
        }
    }

    public func fetchAllPlaylists() throws -> [PlaylistSummary] {
        let sql = """
            SELECT
                p.id,
                p.name,
                COUNT(af.id) AS track_count,
                p.updated_at
            FROM playlists p
            LEFT JOIN playlist_items pi ON pi.playlist_id = p.id
            LEFT JOIN audio_files af ON af.track_id = pi.track_id AND af.status = 'ok'
            GROUP BY p.id
            ORDER BY p.updated_at DESC, p.id DESC
            """
        return try db.writer.read { db in
            try PlaylistSummary.fetchAll(db, sql: sql)
        }
    }

    public func addTracks(_ trackIds: [Int64], toPlaylist playlistId: Int64) throws {
        guard !trackIds.isEmpty else { return }
        try db.writer.write { db in
            let maxPos = try Int.fetchOne(
                db,
                sql: "SELECT COALESCE(MAX(position), -1) FROM playlist_items WHERE playlist_id = ?",
                arguments: [playlistId]
            ) ?? -1

            var nextPos = maxPos + 1
            for trackId in trackIds {
                var item = PlaylistItemRecord(
                    playlistId: playlistId,
                    trackId: trackId,
                    position: nextPos
                )
                try item.insert(db)
                nextPos += 1
            }
            try db.execute(
                sql: "UPDATE playlists SET updated_at = CURRENT_TIMESTAMP WHERE id = ?",
                arguments: [playlistId]
            )
        }
    }

    public func removeItem(playlistItemId: Int64) throws {
        try db.writer.write { db in
            _ = try PlaylistItemRecord.deleteOne(db, key: playlistItemId)
        }
    }

    public func fetchTracks(inPlaylist playlistId: Int64) throws -> [PlaylistTrackEntry] {
        let sql = """
            SELECT
                pi.id AS item_id,
                pi.position AS item_position,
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
            FROM playlist_items pi
            INNER JOIN tracks t ON t.id = pi.track_id
            INNER JOIN audio_files af ON af.track_id = t.id AND af.status = 'ok'
            INNER JOIN scan_roots sr ON sr.id = af.scan_root_id
            WHERE pi.playlist_id = ?
            ORDER BY pi.position ASC, pi.id ASC
            """
        return try db.writer.read { db in
            let rows = try Row.fetchAll(db, sql: sql, arguments: [playlistId])
            return rows.compactMap { row -> PlaylistTrackEntry? in
                guard let track = try? TrackRow(row: row) else { return nil }
                let itemId: Int64 = row["item_id"]
                let position: Int = row["item_position"]
                return PlaylistTrackEntry(itemId: itemId, position: position, track: track)
            }
        }
    }
}
