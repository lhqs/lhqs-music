import XCTest
@testable import Core

final class DatabaseRepositoryTests: XCTestCase {
    private func makeInMemoryDB() throws -> DatabaseManager {
        try DatabaseManager(inMemory: true)
    }

    func testFileBackedWALDatabaseCreationAndMigration() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lhqs-music-db-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("library.sqlite")
        let db = try DatabaseManager(databaseURL: dbURL)

        let journalMode: String? = try db.writer.read { db in
            try String.fetchOne(db, sql: "PRAGMA journal_mode")
        }
        XCTAssertEqual(journalMode?.lowercased(), "wal")

        let foreignKeys: Int? = try db.writer.read { db in
            try Int.fetchOne(db, sql: "PRAGMA foreign_keys")
        }
        XCTAssertEqual(foreignKeys, 1)
    }

    func testScanRootRepositoryCRUD() throws {
        let db = try makeInMemoryDB()
        let repo = ScanRootRepository(db: db)

        let root1 = try repo.upsert(path: "/Users/test/Music")
        XCTAssertNotNil(root1.id)
        XCTAssertEqual(root1.status, .available)

        // Upserting same path updates instead of duplicating
        let root1Again = try repo.upsert(path: "/Users/test/Music", bookmarkData: Data([1, 2, 3]))
        XCTAssertEqual(root1Again.id, root1.id)
        XCTAssertEqual(root1Again.bookmarkData, Data([1, 2, 3]))

        let all = try repo.fetchAll()
        XCTAssertEqual(all.count, 1)

        try repo.updateStatus(id: root1.id!, status: .offline)
        let fetched = try repo.fetch(id: root1.id!)
        XCTAssertEqual(fetched?.status, .offline)

        let scanDate = Date(timeIntervalSince1970: 1_700_000_000)
        try repo.updateLastScanned(id: root1.id!, date: scanDate)
        let afterScan = try repo.fetch(id: root1.id!)
        XCTAssertNotNil(afterScan?.lastScannedAt)

        try repo.delete(id: root1.id!)
        XCTAssertTrue(try repo.fetchAll().isEmpty)
    }

    func testTrackAndAudioFileRepositoriesAndCascade() throws {
        let db = try makeInMemoryDB()
        let rootRepo = ScanRootRepository(db: db)
        let trackRepo = TrackRepository(db: db)
        let fileRepo = AudioFileRepository(db: db)

        let root = try rootRepo.upsert(path: "/Users/test/Music")
        let rootId = try XCTUnwrap(root.id)

        let tracks = try trackRepo.insertBatch([
            TrackRecord(
                title: "晴天",
                artist: "周杰伦",
                albumArtist: "周杰伦",
                album: "叶惠美",
                duration: 269.0,
                searchText: "晴天 周杰伦 叶惠美",
                sortTitle: "晴天"
            ),
            TrackRecord(
                title: "夜曲",
                artist: "周杰伦",
                albumArtist: "周杰伦",
                album: "十一月的萧邦",
                duration: 226.0,
                searchText: "夜曲 周杰伦 十一月的萧邦",
                sortTitle: "夜曲"
            )
        ])
        XCTAssertEqual(tracks.count, 2)
        XCTAssertEqual(try trackRepo.count(), 2)

        let searchResults = try trackRepo.search(normalizedQuery: "晴天")
        XCTAssertEqual(searchResults.count, 1)
        XCTAssertEqual(searchResults.first?.title, "晴天")

        try fileRepo.upsertBatch([
            AudioFileRecord(
                scanRootId: rootId,
                trackId: tracks[0].id,
                relativePath: "晴天.mp3",
                fileSize: 5_000_000,
                modifiedAt: Date(),
                fileExtension: "mp3",
                sampleRate: 44100,
                channels: 2,
                status: .ok
            ),
            AudioFileRecord(
                scanRootId: rootId,
                trackId: nil,
                relativePath: "加密歌曲.ncm",
                fileSize: 8_000_000,
                modifiedAt: Date(),
                fileExtension: "ncm",
                status: .unsupported,
                errorMessage: "Platform DRM encrypted format"
            )
        ])

        let issues = try fileRepo.fetchIssues(scanRootId: rootId)
        XCTAssertEqual(issues.count, 1)
        XCTAssertEqual(issues.first?.relativePath, "加密歌曲.ncm")

        // Deleting root cascades to audio_files
        try rootRepo.delete(id: rootId)
        XCTAssertTrue(try fileRepo.fetchIssues(scanRootId: rootId).isEmpty)
        XCTAssertTrue(try fileRepo.fetchByTrackId(tracks[0].id!).isEmpty)

        // Orphaned tracks cleanup
        let deletedOrphans = try trackRepo.deleteOrphanedTracks()
        XCTAssertEqual(deletedOrphans, 2)
        XCTAssertEqual(try trackRepo.count(), 0)
    }
}
