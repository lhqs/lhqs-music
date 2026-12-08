import Foundation
import GRDB

public struct ScanRootRepository: Sendable {
    private let db: DatabaseManager

    public init(db: DatabaseManager) {
        self.db = db
    }

    @discardableResult
    public func upsert(path: String, bookmarkData: Data? = nil) throws -> ScanRootRecord {
        defer { db.invalidateTrackCache() }
        return try db.writer.write { db in
            if var existing = try ScanRootRecord
                .filter(Column("path") == path)
                .fetchOne(db) {
                if let bookmarkData {
                    existing.bookmarkData = bookmarkData
                }
                existing.status = .available
                try existing.update(db)
                return existing
            }
            var record = ScanRootRecord(path: path, bookmarkData: bookmarkData)
            try record.insert(db)
            return record
        }
    }

    public func fetchAll() throws -> [ScanRootRecord] {
        try db.writer.read { db in
            try ScanRootRecord
                .order(Column("created_at").asc)
                .fetchAll(db)
        }
    }

    public func fetch(id: Int64) throws -> ScanRootRecord? {
        try db.writer.read { db in
            try ScanRootRecord.fetchOne(db, key: id)
        }
    }

    public func updateStatus(id: Int64, status: ScanRootStatus) throws {
        try db.writer.write { db in
            try db.execute(
                sql: "UPDATE scan_roots SET status = ? WHERE id = ?",
                arguments: [status.rawValue, id]
            )
        }
    }

    public func updateLastScanned(id: Int64, date: Date = Date()) throws {
        try db.writer.write { db in
            try db.execute(
                sql: "UPDATE scan_roots SET last_scanned_at = ? WHERE id = ?",
                arguments: [date, id]
            )
        }
    }

    public func delete(id: Int64) throws {
        defer { db.invalidateTrackCache() }
        try db.writer.write { db in
            _ = try ScanRootRecord.deleteOne(db, key: id)
        }
    }
}
