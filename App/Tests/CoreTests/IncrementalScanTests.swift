import XCTest
@testable import Core

private final class CountingMetadataReader: MetadataReader, @unchecked Sendable {
    private let lock = NSLock()
    private let inner = AVFoundationMetadataReader()
    var callCount = 0

    func readMetadata(from url: URL) async throws -> ExtractedMetadata {
        lock.withLock { callCount += 1 }
        return try await inner.readMetadata(from: url)
    }

    func resetCount() {
        lock.withLock { callCount = 0 }
    }
}

final class IncrementalScanTests: XCTestCase {
    func testIncrementalSkipRenameAndOfflineRoot() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lhqs-incr-test-\(UUID().uuidString)", isDirectory: true)
        let musicDir = tempDir.appendingPathComponent("music", isDirectory: true)
        let cacheDir = tempDir.appendingPathComponent("cache", isDirectory: true)
        try FileManager.default.createDirectory(at: musicDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileA = musicDir.appendingPathComponent("song_a.wav")
        try makeMinimalWAVData(durationSeconds: 0.2).write(to: fileA)

        let db = try DatabaseManager(inMemory: true)
        let rootRepo = ScanRootRepository(db: db)
        let trackRepo = TrackRepository(db: db)
        let fileRepo = AudioFileRepository(db: db)
        let cache = try ArtworkCache(cacheDirectory: cacheDir)
        let reader = CountingMetadataReader()
        let scanner = LibraryScanner(db: db, metadataReader: reader, artworkCache: cache)

        let root = try rootRepo.upsert(path: musicDir.path)

        // 1. Initial scan
        let p1 = try await scanner.scan(root: root)
        XCTAssertEqual(p1.importedCount, 1)
        XCTAssertEqual(reader.callCount, 1)

        // 2. Second scan (unchanged) -> 0 metadata reads
        reader.resetCount()
        let p2 = try await scanner.scan(root: root)
        XCTAssertEqual(p2.unchangedCount, 1)
        XCTAssertEqual(p2.importedCount, 0)
        XCTAssertEqual(reader.callCount, 0)

        let originalTrackId = try trackRepo.fetchTrackRows().first?.id

        // 3. Same-volume rename -> 0 metadata reads, track_id preserved
        let fileB = musicDir.appendingPathComponent("song_b.wav")
        try FileManager.default.moveItem(at: fileA, to: fileB)
        reader.resetCount()
        let p3 = try await scanner.scan(root: root)
        XCTAssertEqual(p3.unchangedCount, 1)
        XCTAssertEqual(reader.callCount, 0)

        let rowsAfterRename = try trackRepo.fetchTrackRows()
        XCTAssertEqual(rowsAfterRename.count, 1)
        XCTAssertEqual(rowsAfterRename.first?.id, originalTrackId)
        XCTAssertEqual(rowsAfterRename.first?.relativePath, "song_b.wav")

        // 4. Offline root -> marked .offline, tracks NOT marked .missing
        try FileManager.default.removeItem(at: musicDir)
        do {
            _ = try await scanner.scan(root: root)
            XCTFail("Expected rootUnavailable error")
        } catch LibraryScannerError.rootUnavailable {
            // expected
        }

        let updatedRoot = try rootRepo.fetch(id: root.id!)
        XCTAssertEqual(updatedRoot?.status, .offline)
        XCTAssertTrue(try fileRepo.fetchIssueRows(scanRootId: root.id!).isEmpty)
        XCTAssertEqual(try trackRepo.fetchTrackRows().count, 1)
    }

    func testDirectoryWatcherDetectsFileChange() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lhqs-watch-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let detected = expectation(description: "FSEvents detects new file")
        detected.assertForOverFulfill = false
        let watcher = DirectoryWatcher(debounceInterval: 0.2) { paths in
            if !paths.isEmpty {
                detected.fulfill()
            }
        }
        watcher.updateWatchedPaths([tempDir.path])
        try await Task.sleep(for: .milliseconds(250))

        try Data("hello".utf8).write(to: tempDir.appendingPathComponent("test.txt"))
        await fulfillment(of: [detected], timeout: 3.0)
        watcher.stop()
    }

    private func makeMinimalWAVData(durationSeconds: Double) -> Data {
        let sampleRate: UInt32 = 44100
        let channels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let numSamples = UInt32(Double(sampleRate) * durationSeconds)
        let dataSize = numSamples * UInt32(channels) * UInt32(bitsPerSample / 8)
        let chunkSize = 36 + dataSize

        var data = Data()
        data.append(contentsOf: "RIFF".utf8)
        data.append(contentsOf: withUnsafeBytes(of: chunkSize.littleEndian) { Array($0) })
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8)
        data.append(contentsOf: withUnsafeBytes(of: UInt32(16).littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: UInt16(1).littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: channels.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: sampleRate.littleEndian) { Array($0) })
        let byteRate = sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8)
        data.append(contentsOf: withUnsafeBytes(of: byteRate.littleEndian) { Array($0) })
        let blockAlign = channels * (bitsPerSample / 8)
        data.append(contentsOf: withUnsafeBytes(of: blockAlign.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: bitsPerSample.littleEndian) { Array($0) })
        data.append(contentsOf: "data".utf8)
        data.append(contentsOf: withUnsafeBytes(of: dataSize.littleEndian) { Array($0) })
        data.append(Data(count: Int(dataSize)))
        return data
    }
}
