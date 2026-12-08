import XCTest
@testable import Core

final class PlaylistAndHistoryTests: XCTestCase {
    func testPlaylistsAndPlayHistoryCRUD() throws {
        let db = try DatabaseManager(inMemory: true)
        let rootRepo = ScanRootRepository(db: db)
        let trackRepo = TrackRepository(db: db)
        let fileRepo = AudioFileRepository(db: db)
        let playlistRepo = PlaylistRepository(db: db)
        let historyRepo = PlayHistoryRepository(db: db)

        let root = try rootRepo.upsert(path: "/Users/test/Music")
        let rootId = try XCTUnwrap(root.id)

        let t1 = try trackRepo.insert(TrackRecord(title: "晴天", artist: "周杰伦", album: "叶惠美", duration: 269))
        let t2 = try trackRepo.insert(TrackRecord(title: "七里香", artist: "周杰伦", album: "七里香", duration: 299))

        try fileRepo.upsertBatch([
            AudioFileRecord(scanRootId: rootId, trackId: t1.id, relativePath: "1.mp3", fileSize: 1000, modifiedAt: Date(), fileExtension: "mp3", status: .ok),
            AudioFileRecord(scanRootId: rootId, trackId: t2.id, relativePath: "2.mp3", fileSize: 1000, modifiedAt: Date(), fileExtension: "mp3", status: .ok)
        ])

        // Create playlist & add tracks (including duplicate)
        let pl = try playlistRepo.createPlaylist(name: "华语精选")
        let pid = try XCTUnwrap(pl.id)
        try playlistRepo.addTracks([t1.id!, t2.id!, t1.id!], toPlaylist: pid)

        let summaries = try playlistRepo.fetchAllPlaylists()
        XCTAssertEqual(summaries.count, 1)
        XCTAssertEqual(summaries.first?.trackCount, 3)

        let entries = try playlistRepo.fetchTracks(inPlaylist: pid)
        XCTAssertEqual(entries.map(\.track.title), ["晴天", "七里香", "晴天"])

        // Remove middle item
        try playlistRepo.removeItem(playlistItemId: entries[1].itemId)
        let afterRemove = try playlistRepo.fetchTracks(inPlaylist: pid)
        XCTAssertEqual(afterRemove.map(\.track.title), ["晴天", "晴天"])

        // Rename & delete
        try playlistRepo.renamePlaylist(id: pid, name: "周杰伦精选")
        XCTAssertEqual(try playlistRepo.fetchAllPlaylists().first?.name, "周杰伦精选")

        // Play history
        try historyRepo.recordPlay(trackId: t1.id!, playedAt: Date(timeIntervalSince1970: 1000))
        try historyRepo.recordPlay(trackId: t2.id!, playedAt: Date(timeIntervalSince1970: 2000))
        let recent = try historyRepo.fetchRecent()
        XCTAssertEqual(recent.map(\.track.title), ["七里香", "晴天"])

        try historyRepo.clearHistory()
        XCTAssertTrue(try historyRepo.fetchRecent().isEmpty)

        try playlistRepo.deletePlaylist(id: pid)
        XCTAssertTrue(try playlistRepo.fetchAllPlaylists().isEmpty)
    }
}
