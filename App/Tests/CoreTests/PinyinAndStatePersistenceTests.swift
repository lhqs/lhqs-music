import XCTest
@testable import Core

private final class StubAudioEngine: AudioEngineProtocol, @unchecked Sendable {
    var onCompleted: (@Sendable () -> Void)?
    var onGaplessTransition: (@Sendable (URL, Double) -> Void)?
    var onError: (@Sendable (String) -> Void)?

    func setCallbacks(
        onCompleted: (@Sendable () -> Void)?,
        onGaplessTransition: (@Sendable (URL, Double) -> Void)?,
        onError: (@Sendable (String) -> Void)?
    ) {
        self.onCompleted = onCompleted
        self.onGaplessTransition = onGaplessTransition
        self.onError = onError
    }

    func loadAndPlay(url: URL, startTime: Double) async throws -> Double { 200.0 }
    func preparePaused(url: URL, startTime: Double) async throws -> Double { 200.0 }
    func preScheduleNext(url: URL?) {}
    func play() {}
    func pause() {}
    func stop() {}
    func seek(to seconds: Double) {}
    func setVolume(_ volume: Float) {}
    func setReplayGainMultiplier(_ multiplier: Float) {}
    func setFadeEnabled(_ enabled: Bool) {}
    func currentPosition() async -> Double { 0 }
}

final class PinyinAndStatePersistenceTests: XCTestCase {
    func testPinyinInitialsSearchAndSorting() throws {
        let py = TextNormalizer.pinyin("周杰伦")
        XCTAssertEqual(py.full, "zhou jie lun")
        XCTAssertEqual(py.compact, "zhoujielun")
        XCTAssertEqual(py.initials, "zjl")

        let db = try DatabaseManager(inMemory: true)
        let rootRepo = ScanRootRepository(db: db)
        let trackRepo = TrackRepository(db: db)
        let fileRepo = AudioFileRepository(db: db)

        let root = try rootRepo.upsert(path: "/Users/test/Music")
        let rootId = try XCTUnwrap(root.id)

        let t1 = try trackRepo.insert(TrackRecord(
            title: "晴天",
            artist: "周杰伦",
            duration: 269,
            searchText: TextNormalizer.buildSearchText(title: "晴天", artist: "周杰伦", album: ""),
            sortTitle: TextNormalizer.buildSortTitle("晴天")
        ))
        let t2 = try trackRepo.insert(TrackRecord(
            title: "爱你",
            artist: "王心凌",
            duration: 210,
            searchText: TextNormalizer.buildSearchText(title: "爱你", artist: "王心凌", album: ""),
            sortTitle: TextNormalizer.buildSortTitle("爱你")
        ))

        try fileRepo.upsertBatch([
            AudioFileRecord(scanRootId: rootId, trackId: t1.id, relativePath: "1.mp3", fileSize: 1000, modifiedAt: Date(), fileExtension: "mp3", status: .ok),
            AudioFileRecord(scanRootId: rootId, trackId: t2.id, relativePath: "2.mp3", fileSize: 1000, modifiedAt: Date(), fileExtension: "mp3", status: .ok)
        ])

        // Initials search
        let byInitials = try trackRepo.fetchTrackRows(query: "zjl")
        XCTAssertEqual(byInitials.count, 1)
        XCTAssertEqual(byInitials.first?.title, "晴天")

        // Full pinyin search
        let byPinyin = try trackRepo.fetchTrackRows(query: "aini")
        XCTAssertEqual(byPinyin.count, 1)
        XCTAssertEqual(byPinyin.first?.title, "爱你")

        // Pinyin title sort: "ai ni" < "qing tian"
        let sorted = try trackRepo.fetchTrackRows(orderedBy: .titleAsc)
        XCTAssertEqual(sorted.map(\.title), ["爱你", "晴天"])
    }

    @MainActor
    func testPlaybackStatePersistenceAndRestore() async throws {
        let db = try DatabaseManager(inMemory: true)
        let rootRepo = ScanRootRepository(db: db)
        let trackRepo = TrackRepository(db: db)
        let fileRepo = AudioFileRepository(db: db)
        let stateRepo = PlaybackStateRepository(db: db)

        let root = try rootRepo.upsert(path: "/Users/test/Music")
        let rootId = try XCTUnwrap(root.id)

        let t1 = try trackRepo.insert(TrackRecord(title: "Song 1", duration: 200))
        let t2 = try trackRepo.insert(TrackRecord(title: "Song 2", duration: 200))
        try fileRepo.upsertBatch([
            AudioFileRecord(scanRootId: rootId, trackId: t1.id, relativePath: "1.mp3", fileSize: 1000, modifiedAt: Date(), fileExtension: "mp3", status: .ok),
            AudioFileRecord(scanRootId: rootId, trackId: t2.id, relativePath: "2.mp3", fileSize: 1000, modifiedAt: Date(), fileExtension: "mp3", status: .ok)
        ])

        let rows = try trackRepo.fetchTrackRows(orderedBy: .titleAsc)
        let coord1 = PlayerCoordinator(
            playback: PlaybackController(engine: StubAudioEngine()),
            stateRepo: stateRepo,
            trackRepo: trackRepo
        )
        coord1.playAll(rows, startingAt: 1)
        try await Task.sleep(for: .milliseconds(30))
        coord1.playback.setVolume(0.65)
        coord1.playback.seek(to: 42.5)
        coord1.cyclePlayMode() // sequential -> repeatAll

        // Restore in a fresh coordinator
        let coord2 = PlayerCoordinator(
            playback: PlaybackController(engine: StubAudioEngine()),
            stateRepo: stateRepo,
            trackRepo: trackRepo
        )
        coord2.restoreLastState()
        try await Task.sleep(for: .milliseconds(30))

        XCTAssertEqual(coord2.queue.items.count, 2)
        XCTAssertEqual(coord2.queue.currentTrack?.id, rows[1].id)
        XCTAssertEqual(coord2.queue.playMode, .repeatAll)
        XCTAssertEqual(coord2.playback.volume, 0.65, accuracy: 0.01)
        XCTAssertEqual(coord2.playback.currentTime, 42.5, accuracy: 0.1)
        XCTAssertEqual(coord2.playback.status, .paused)
    }
}
