import Foundation
import GRDB

public struct PlaybackStateRepository: Sendable {
    private let db: DatabaseManager

    public init(db: DatabaseManager) {
        self.db = db
    }

    public func save(_ state: PlaybackStateRecord) throws {
        try db.writer.write { db in
            var copy = state
            copy.id = 1
            copy.updatedAt = Date()
            try copy.save(db)
        }
    }

    /// Lightweight delta update that skips re-writing the potentially huge queue JSON column.
    public func saveProgressAndControls(
        currentTrackId: Int64?,
        positionSeconds: Double,
        volume: Double,
        playMode: PlayMode
    ) throws {
        let now = Date()
        try db.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO playback_state (
                        id, current_track_id, position_seconds, volume, play_mode, updated_at
                    ) VALUES (1, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        current_track_id = excluded.current_track_id,
                        position_seconds = excluded.position_seconds,
                        volume = excluded.volume,
                        play_mode = excluded.play_mode,
                        updated_at = excluded.updated_at
                    """,
                arguments: [currentTrackId, positionSeconds, volume, playMode.rawValue, now]
            )
        }
    }

    public func load() throws -> PlaybackStateRecord? {
        try db.writer.read { db in
            try PlaybackStateRecord.fetchOne(db, key: 1)
        }
    }
}
