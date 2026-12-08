import Foundation
import GRDB

public struct PlayHistoryRepository: Sendable {
    private let db: DatabaseManager

    public init(db: DatabaseManager) {
        self.db = db
    }

    public func recordPlay(trackId: Int64, playedAt: Date = Date()) throws {
        try db.writer.write { db in
            var record = PlayHistoryRecord(trackId: trackId, playedAt: playedAt)
            try record.insert(db)
        }
    }

    public func fetchRecent(limit: Int = 100) throws -> [PlayHistoryEntry] {
        let sql = """
            SELECT
                ph.id AS history_id,
                ph.played_at AS played_at,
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
            FROM play_history ph
            INNER JOIN tracks t ON t.id = ph.track_id
            INNER JOIN audio_files af ON af.track_id = t.id AND af.status = 'ok'
            INNER JOIN scan_roots sr ON sr.id = af.scan_root_id
            ORDER BY ph.played_at DESC, ph.id DESC
            LIMIT ?
            """
        return try db.writer.read { db in
            let rows = try Row.fetchAll(db, sql: sql, arguments: [limit])
            return rows.compactMap { row -> PlayHistoryEntry? in
                guard let track = try? TrackRow(row: row) else { return nil }
                let historyId: Int64 = row["history_id"]
                let playedAt: Date = row["played_at"]
                return PlayHistoryEntry(historyId: historyId, playedAt: playedAt, track: track)
            }
        }
    }

    public func clearHistory() throws {
        try db.writer.write { db in
            _ = try PlayHistoryRecord.deleteAll(db)
        }
    }
}
