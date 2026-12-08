import Foundation
import GRDB

public struct AudioFileRepository: Sendable {
    private let db: DatabaseManager

    public init(db: DatabaseManager) {
        self.db = db
    }

    @discardableResult
    public func upsert(_ file: AudioFileRecord) throws -> AudioFileRecord {
        try db.writer.write { db in
            try upsertInDatabase(file, db: db)
        }
    }

    public func upsertBatch(_ files: [AudioFileRecord]) throws {
        guard !files.isEmpty else { return }
        try db.writer.write { db in
            for file in files {
                _ = try upsertInDatabase(file, db: db)
            }
        }
    }

    public func fetch(scanRootId: Int64, relativePath: String) throws -> AudioFileRecord? {
        try db.writer.read { db in
            try AudioFileRecord
                .filter(Column("scan_root_id") == scanRootId && Column("relative_path") == relativePath)
                .fetchOne(db)
        }
    }

    public func fetchByTrackId(_ trackId: Int64) throws -> [AudioFileRecord] {
        try db.writer.read { db in
            try AudioFileRecord
                .filter(Column("track_id") == trackId)
                .fetchAll(db)
        }
    }

    public func fetchIssues(scanRootId: Int64? = nil) throws -> [AudioFileRecord] {
        try db.writer.read { db in
            var request = AudioFileRecord
                .filter(Column("status") != AudioFileStatus.ok.rawValue)
            if let scanRootId {
                request = request.filter(Column("scan_root_id") == scanRootId)
            }
            return try request
                .order(Column("relative_path").asc)
                .fetchAll(db)
        }
    }

    public func fetchIssueRows(scanRootId: Int64? = nil) throws -> [AudioFileIssueRow] {
        var sql = """
            SELECT
                af.id,
                af.scan_root_id,
                sr.path AS root_path,
                af.relative_path,
                af.extension,
                af.file_size,
                af.status,
                af.error_message
            FROM audio_files af
            INNER JOIN scan_roots sr ON sr.id = af.scan_root_id
            WHERE af.status != 'ok'
            """
        var arguments: StatementArguments = []
        if let scanRootId {
            sql += " AND af.scan_root_id = ?"
            arguments = [scanRootId]
        }
        sql += " ORDER BY af.status ASC, af.relative_path ASC"

        return try db.writer.read { db in
            try AudioFileIssueRow.fetchAll(db, sql: sql, arguments: arguments)
        }
    }

    public func markMissing(ids: [Int64]) throws {
        guard !ids.isEmpty else { return }
        try db.writer.write { db in
            _ = try AudioFileRecord
                .filter(ids.contains(Column("id")))
                .updateAll(db, Column("status").set(to: AudioFileStatus.missing.rawValue))
        }
    }

    public func deleteByRoot(scanRootId: Int64) throws {
        try db.writer.write { db in
            _ = try AudioFileRecord
                .filter(Column("scan_root_id") == scanRootId)
                .deleteAll(db)
        }
    }

    private func upsertInDatabase(_ file: AudioFileRecord, db: Database) throws -> AudioFileRecord {
        if var existing = try AudioFileRecord
            .filter(Column("scan_root_id") == file.scanRootId && Column("relative_path") == file.relativePath)
            .fetchOne(db) {
            var updated = file
            updated.id = existing.id
            if updated.trackId == nil {
                updated.trackId = existing.trackId
            }
            try updated.update(db)
            existing = updated
            return existing
        }
        var inserted = file
        try inserted.insert(db)
        return inserted
    }
}
