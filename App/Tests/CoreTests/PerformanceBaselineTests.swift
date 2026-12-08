import XCTest
@testable import Core

final class PerformanceBaselineTests: XCTestCase {
    func testTenThousandTrackColdStartAndSearchLatency() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lhqs-perf-10k-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("library.sqlite")
        do {
            let setupDB = try DatabaseManager(databaseURL: dbURL)
            let root = try ScanRootRepository(db: setupDB).upsert(path: "/Users/perf/Music")
            let rootId = try XCTUnwrap(root.id)

            var tracks: [TrackRecord] = []
            tracks.reserveCapacity(10_000)
            for i in 0..<10_000 {
                let title = (i % 500 == 0) ? "晴天 \(i)" : "歌曲标题 \(i)"
                let artist = (i % 200 == 0) ? "周杰伦" : "艺术家 \(i % 100)"
                let album = (i % 300 == 0) ? "叶惠美" : "专辑 \(i % 50)"
                tracks.append(TrackRecord(
                    title: title,
                    artist: artist,
                    albumArtist: artist,
                    album: album,
                    duration: Double(180 + (i % 120)),
                    searchText: TextNormalizer.buildSearchText(title: title, artist: artist, album: album),
                    sortTitle: TextNormalizer.buildSortTitle(title)
                ))
            }
            let inserted = try TrackRepository(db: setupDB).insertBatch(tracks)

            var audioFiles: [AudioFileRecord] = []
            audioFiles.reserveCapacity(10_000)
            for (idx, t) in inserted.enumerated() {
                audioFiles.append(AudioFileRecord(
                    scanRootId: rootId,
                    trackId: t.id,
                    relativePath: "track_\(idx).mp3",
                    fileSize: 4_000_000,
                    modifiedAt: Date(),
                    fileExtension: "mp3",
                    sampleRate: 44100,
                    channels: 2,
                    status: .ok
                ))
            }
            try AudioFileRepository(db: setupDB).upsertBatch(audioFiles)
        }

        // Measure cold start: open DB + fetch all 10,000 TrackRows
        let clock = ContinuousClock()
        let coldStartStart = clock.now
        let coldDB = try DatabaseManager(databaseURL: dbURL)
        let trackRepo = TrackRepository(db: coldDB)
        let allRows = try trackRepo.fetchTrackRows()
        let coldStartDuration = clock.now - coldStartStart
        let coldStartMs = durationMs(coldStartDuration)

        XCTAssertEqual(allRows.count, 10_000)
        print("[Perf 10k] Cold-start DB open + 10,000 TrackRows fetch: \(String(format: "%.2f", coldStartMs)) ms")
        XCTAssertLessThan(coldStartMs, 500.0)

        // Measure 2-char Chinese search
        let searchStart = clock.now
        let q1 = try trackRepo.fetchTrackRows(query: "晴天")
        let searchMs = durationMs(clock.now - searchStart)
        print("[Perf 10k] Search '晴天' (\(q1.count) hits): \(String(format: "%.2f", searchMs)) ms")
        XCTAssertEqual(q1.count, 20)
        XCTAssertLessThan(searchMs, 50.0)

        // Measure Traditional Chinese search
        let tradStart = clock.now
        let q2 = try trackRepo.fetchTrackRows(query: "葉惠美")
        let tradMs = durationMs(clock.now - tradStart)
        print("[Perf 10k] Search '葉惠美' (\(q2.count) hits): \(String(format: "%.2f", tradMs)) ms")
        XCTAssertGreaterThan(q2.count, 0)
        XCTAssertLessThan(tradMs, 50.0)
    }

    func testRealMusicDirectoryScanBaselineIfPresent() async throws {
        let realPath = "/Users/lhqs/Music/网易云音乐"
        guard FileManager.default.fileExists(atPath: realPath) else {
            throw XCTSkip("Real music directory not present")
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lhqs-perf-real-\(UUID().uuidString)", isDirectory: true)
        let cacheDir = tempDir.appendingPathComponent("artwork", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let db = try DatabaseManager(databaseURL: tempDir.appendingPathComponent("library.sqlite"))
        let rootRepo = ScanRootRepository(db: db)
        let trackRepo = TrackRepository(db: db)
        let fileRepo = AudioFileRepository(db: db)
        let cache = try ArtworkCache(cacheDirectory: cacheDir)
        let scanner = LibraryScanner(db: db, artworkCache: cache)

        let root = try rootRepo.upsert(path: realPath)

        let clock = ContinuousClock()
        let scanStart = clock.now
        let progress = try await scanner.scan(root: root)
        let scanMs = durationMs(clock.now - scanStart)

        let rows = try trackRepo.fetchTrackRows()
        let issues = try fileRepo.fetchIssueRows()
        let cachedArtworks = try FileManager.default.contentsOfDirectory(atPath: cacheDir.path)

        print("[Perf Real] Full scan '\(realPath)': \(String(format: "%.2f", scanMs)) ms | imported=\(progress.importedCount), issues=\(progress.issueCount), uniqueArtworks=\(cachedArtworks.count)")
        XCTAssertEqual(rows.count, 244)
        XCTAssertEqual(issues.count, 294)
        XCTAssertLessThanOrEqual(cachedArtworks.count, rows.count)
    }

    private func durationMs(_ d: Duration) -> Double {
        let (sec, atto) = d.components
        return Double(sec) * 1000.0 + Double(atto) / 1e15
    }
}
