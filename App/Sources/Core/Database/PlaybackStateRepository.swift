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

    public func load() throws -> PlaybackStateRecord? {
        try db.writer.read { db in
            try PlaybackStateRecord.fetchOne(db, key: 1)
        }
    }
}
