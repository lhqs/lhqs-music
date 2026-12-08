import XCTest
@testable import Core

final class PerformanceBaselineTests: XCTestCase {
    func testTenThousandTrackColdStartAndSearchLatency() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lhqs-perf-10k-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let clock = ContinuousClock()
        let dbURL = tempDir.appendingPathComponent("library.sqlite")

        let setupStart = clock.now
        let root: ScanRootRecord
        do {
            let setupDB = try DatabaseManager(databaseURL: dbURL)
            root = try ScanRootRepository(db: setupDB).upsert(path: "/Users/perf/Music")
            let rootId = try XCTUnwrap(root.id)

            var tracks: [TrackRecord] = []
            tracks.reserveCapacity(10_000)
            for i in 0..<10_000 {
                let title = (i % 500 == 0) ? "晴天 \(i)" : "歌曲标题 \(i)"
                let artist = (i % 200 == 0) ? "周杰伦" : "艺术家 \(i % 100)"
                let album = (i % 300 == 0) ? "叶惠美" : "专辑 \(i % 50)"
                let (searchText, sortTitle) = TextNormalizer.buildSearchAndSort(
                    title: title,
                    artist: artist,
                    album: album
                )
                tracks.append(TrackRecord(
                    title: title,
                    artist: artist,
                    albumArtist: artist,
                    album: album,
                    duration: Double(180 + (i % 120)),
                    searchText: searchText,
                    sortTitle: sortTitle
                ))
            }
            let inserted = try TrackRepository(db: setupDB).insertBatch(tracks)

            var audioFiles: [AudioFileRecord] = []
            audioFiles.reserveCapacity(10_000)
            for (idx, t) in inserted.enumerated() {
                audioFiles.append(AudioFileRecord(
                    scanRootId: rootId,
                    trackId: t.id,
                    relativePath: "Artist_\(idx % 100)/Album_\(idx % 50)/track_\(idx).mp3",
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
        let setupMs = durationMs(clock.now - setupStart)
        print("[Perf 10k] Setup (10,000 TextNormalizer + SQLite insertBatch + upsertBatch): \(String(format: "%.2f", setupMs)) ms")

        // Measure cold start: open DB + fetch all 10,000 TrackRows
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

        // Measure Pinyin initials search
        let pyStart = clock.now
        let q3 = try trackRepo.fetchTrackRows(query: "zjl")
        let pyMs = durationMs(clock.now - pyStart)
        print("[Perf 10k] Search 'zjl' (\(q3.count) hits): \(String(format: "%.2f", pyMs)) ms")
        XCTAssertEqual(q3.count, 50)
        XCTAssertLessThan(pyMs, 50.0)

        // Measure O(N) FolderTreeBuilder on 10,000 nested tracks
        let treeStart = clock.now
        let tree = FolderTreeBuilder.build(roots: [root], tracks: allRows)
        let treeMs = durationMs(clock.now - treeStart)
        print("[Perf 10k] FolderTreeBuilder (10,000 tracks, 100 artists x 50 albums): \(String(format: "%.2f", treeMs)) ms")
        XCTAssertEqual(tree.count, 1)

        // Measure PlaybackState delta save vs full 10k-queue save
        let stateRepo = PlaybackStateRepository(db: coldDB)
        let deltaStart = clock.now
        for step in 0..<20 {
            try stateRepo.saveProgressAndControls(
                currentTrackId: allRows[0].id,
                positionSeconds: Double(step),
                volume: 0.75,
                playMode: .sequential
            )
        }
        let deltaMs = durationMs(clock.now - deltaStart) / 20.0
        print("[Perf 10k] PlaybackState delta save (avg of 20): \(String(format: "%.3f", deltaMs)) ms")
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

        // Incremental re-scan (unchanged directory)
        let incrStart = clock.now
        let incrProgress = try await scanner.scan(root: root)
        let incrMs = durationMs(clock.now - incrStart)
        print("[Perf Real] Incremental re-scan (unchanged): \(String(format: "%.2f", incrMs)) ms | unchanged=\(incrProgress.unchangedCount)")
        XCTAssertEqual(incrProgress.importedCount, 0)

        // Waveform analysis on first real MP3 (cold & cached)
        if let firstRow = rows.first {
            let url = URL(fileURLWithPath: firstRow.fullPath)
            let wStart = clock.now
            let peaks = await WaveformAnalyzer.analyze(url: url, bucketCount: 80)
            let wColdMs = durationMs(clock.now - wStart)
            let wCacheStart = clock.now
            let peaks2 = await WaveformAnalyzer.analyze(url: url, bucketCount: 80)
            let wCacheMs = durationMs(clock.now - wCacheStart)
            print("[Perf Real] WaveformAnalyzer cold: \(String(format: "%.2f", wColdMs)) ms | cached: \(String(format: "%.4f", wCacheMs)) ms | buckets=\(peaks.count)")
            XCTAssertEqual(peaks.count, 80)
            XCTAssertEqual(peaks, peaks2)
        }
    }

    private func durationMs(_ d: Duration) -> Double {
        let (sec, atto) = d.components
        return Double(sec) * 1000.0 + Double(atto) / 1e15
    }
}
