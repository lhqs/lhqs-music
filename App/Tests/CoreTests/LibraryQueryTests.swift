import XCTest
@testable import Core

final class LibraryQueryTests: XCTestCase {
    func testTrackRowSearchNormalizationAndIssueIsolation() throws {
        let db = try DatabaseManager(inMemory: true)
        let rootRepo = ScanRootRepository(db: db)
        let trackRepo = TrackRepository(db: db)
        let fileRepo = AudioFileRepository(db: db)

        let root = try rootRepo.upsert(path: "/Users/test/Music")
        let rootId = try XCTUnwrap(root.id)

        let t1 = try trackRepo.insert(TrackRecord(
            title: "晴天",
            artist: "周杰伦",
            albumArtist: "周杰伦",
            album: "叶惠美",
            duration: 269,
            searchText: TextNormalizer.buildSearchText(title: "晴天", artist: "周杰伦", album: "叶惠美"),
            sortTitle: TextNormalizer.buildSortTitle("晴天")
        ))
        let t2 = try trackRepo.insert(TrackRecord(
            title: "Jay",
            artist: "周杰伦",
            albumArtist: "周杰伦",
            album: "Jay",
            duration: 200,
            searchText: TextNormalizer.buildSearchText(title: "Jay", artist: "周杰伦", album: "Jay"),
            sortTitle: TextNormalizer.buildSortTitle("Jay")
        ))

        try fileRepo.upsertBatch([
            AudioFileRecord(
                scanRootId: rootId,
                trackId: t1.id,
                relativePath: "晴天.mp3",
                fileSize: 4_000_000,
                modifiedAt: Date(),
                fileExtension: "mp3",
                sampleRate: 44100,
                channels: 2,
                status: .ok
            ),
            AudioFileRecord(
                scanRootId: rootId,
                trackId: t2.id,
                relativePath: "Jay.mp3",
                fileSize: 3_000_000,
                modifiedAt: Date(),
                fileExtension: "mp3",
                sampleRate: 44100,
                channels: 2,
                status: .missing
            ),
            AudioFileRecord(
                scanRootId: rootId,
                trackId: nil,
                relativePath: "locked.ncm",
                fileSize: 5_000_000,
                modifiedAt: Date(),
                fileExtension: "ncm",
                status: .unsupported,
                errorMessage: "加密格式"
            )
        ])

        // Only status='ok' tracks appear in TrackRow results
        let allRows = try trackRepo.fetchTrackRows()
        XCTAssertEqual(allRows.count, 1)
        XCTAssertEqual(allRows.first?.title, "晴天")
        XCTAssertEqual(allRows.first?.fullPath, "/Users/test/Music/晴天.mp3")

        // 1-char & Traditional Chinese search matches Simplified record
        let oneChar = try trackRepo.fetchTrackRows(query: "晴")
        XCTAssertEqual(oneChar.count, 1)

        let traditional = try trackRepo.fetchTrackRows(query: "葉惠美")
        XCTAssertEqual(traditional.count, 1)
        XCTAssertEqual(traditional.first?.title, "晴天")

        // Issue rows include missing and unsupported
        let issues = try fileRepo.fetchIssueRows(scanRootId: rootId)
        XCTAssertEqual(issues.count, 2)
        XCTAssertTrue(issues.contains { $0.fileName == "locked.ncm" && $0.status == .unsupported })
        XCTAssertTrue(issues.contains { $0.fileName == "Jay.mp3" && $0.status == .missing })

        // Album & Artist grouping
        let albums = try trackRepo.fetchAlbums()
        XCTAssertEqual(albums.count, 1)
        XCTAssertEqual(albums.first?.album, "叶惠美")
        XCTAssertEqual(albums.first?.trackCount, 1)

        let artists = try trackRepo.fetchArtists()
        XCTAssertEqual(artists.count, 1)
        XCTAssertEqual(artists.first?.artist, "周杰伦")

        // Folder tree builder
        let tree = FolderTreeBuilder.build(roots: [root], tracks: allRows)
        XCTAssertEqual(tree.count, 1)
        XCTAssertEqual(tree.first?.tracks.count, 1)
    }
}
