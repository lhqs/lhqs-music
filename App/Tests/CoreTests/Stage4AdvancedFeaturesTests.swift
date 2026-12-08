import XCTest
@testable import Core

final class Stage4AdvancedFeaturesTests: XCTestCase {
    func testM3UPlaylistExportAndImportParsing() {
        let track = TrackRow(
            id: 1,
            title: "晴天",
            artist: "周杰伦",
            album: "叶惠美",
            duration: 269.4,
            artworkHash: nil,
            dateAdded: Date(),
            rootPath: "/Users/test/Music",
            relativePath: "周杰伦/晴天.mp3",
            fileExtension: "mp3",
            sampleRate: 44100
        )

        let exported = M3UPlaylistIO.export(tracks: [track])
        XCTAssertTrue(exported.hasPrefix("#EXTM3U\n"))
        XCTAssertTrue(exported.contains("#EXTINF:269,周杰伦 - 晴天"))
        XCTAssertTrue(exported.contains("/Users/test/Music/周杰伦/晴天.mp3"))

        let baseDir = URL(fileURLWithPath: "/Users/test/Music", isDirectory: true)
        let parsed = M3UPlaylistIO.parsePaths(from: exported + "\nrelative/song.flac\n", baseDirectory: baseDir)
        XCTAssertEqual(parsed, [
            "/Users/test/Music/周杰伦/晴天.mp3",
            "/Users/test/Music/relative/song.flac"
        ])
    }

    func testCueSheetParser() {
        let cue = """
        PERFORMER "周杰伦"
        TITLE "叶惠美"
        FILE "叶惠美.flac" WAVE
          TRACK 01 AUDIO
            TITLE "以父之名"
            PERFORMER "周杰伦"
            INDEX 01 00:00:00
          TRACK 02 AUDIO
            TITLE "晴天"
            INDEX 01 05:42:37
        """

        let sheet = CueSheetParser.parse(cue)
        XCTAssertNotNil(sheet)
        XCTAssertEqual(sheet?.albumTitle, "叶惠美")
        XCTAssertEqual(sheet?.albumPerformer, "周杰伦")
        XCTAssertEqual(sheet?.tracks.count, 2)
        XCTAssertEqual(sheet?.tracks[0].title, "以父之名")
        XCTAssertEqual(sheet?.tracks[0].startTimeSeconds ?? -1, 0.0, accuracy: 0.01)
        XCTAssertEqual(sheet?.tracks[1].title, "晴天")
        XCTAssertEqual(sheet?.tracks[1].performer, "周杰伦")
        XCTAssertEqual(sheet?.tracks[1].startTimeSeconds ?? -1, 342.493, accuracy: 0.02)
    }

    func testWaveformAnalyzer() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lhqs-wave-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let wavURL = tempDir.appendingPathComponent("wave.wav")
        try makeToneWAVData(durationSeconds: 0.2).write(to: wavURL)

        let peaks = await WaveformAnalyzer.analyze(url: wavURL, bucketCount: 20)
        XCTAssertEqual(peaks.count, 20)
        XCTAssertEqual(peaks.max() ?? 0, 1.0, accuracy: 0.01)
    }

    func testDuplicateMerge1ToNSourcesAndMetadataEdit() throws {
        let db = try DatabaseManager(inMemory: true)
        let rootRepo = ScanRootRepository(db: db)
        let trackRepo = TrackRepository(db: db)
        let fileRepo = AudioFileRepository(db: db)

        let root = try rootRepo.upsert(path: "/Users/test/Music")
        let rootId = try XCTUnwrap(root.id)

        let t1 = try trackRepo.insert(TrackRecord(
            title: "晴天",
            artist: "周杰伦",
            album: "叶惠美",
            duration: 269,
            searchText: TextNormalizer.buildSearchText(title: "晴天", artist: "周杰伦", album: "叶惠美"),
            sortTitle: TextNormalizer.buildSortTitle("晴天")
        ))
        let t2 = try trackRepo.insert(TrackRecord(
            title: "晴天",
            artist: "周杰伦",
            album: "叶惠美",
            duration: 269,
            searchText: TextNormalizer.buildSearchText(title: "晴天", artist: "周杰伦", album: "叶惠美"),
            sortTitle: TextNormalizer.buildSortTitle("晴天")
        ))

        try fileRepo.upsertBatch([
            AudioFileRecord(scanRootId: rootId, trackId: t1.id, relativePath: "晴天.flac", fileSize: 30_000_000, modifiedAt: Date(), fileExtension: "flac", sampleRate: 44100, channels: 2, status: .ok),
            AudioFileRecord(scanRootId: rootId, trackId: t2.id, relativePath: "晴天.mp3", fileSize: 8_000_000, modifiedAt: Date(), fileExtension: "mp3", sampleRate: 44100, channels: 2, status: .ok)
        ])

        let dupGroups = try trackRepo.findDuplicateGroups()
        XCTAssertEqual(dupGroups.count, 1)
        XCTAssertEqual(dupGroups[0].count, 2)

        try trackRepo.mergeDuplicateTracks(primaryTrackId: t1.id!, duplicateTrackIds: [t2.id!])

        // All Tracks list shows 1 logical track, while 2 physical sources are linked (1:N)
        let rows = try trackRepo.fetchTrackRows()
        XCTAssertEqual(rows.count, 1)

        let sources = try trackRepo.fetchAudioSources(forTrackId: t1.id!)
        XCTAssertEqual(sources.count, 2)
        XCTAssertEqual(Set(sources.map(\.fileExtension)), ["flac", "mp3"])

        // Edit metadata
        try trackRepo.updateMetadata(
            trackId: t1.id!,
            title: "晴天 (Live)",
            artist: "周杰伦",
            albumArtist: "周杰伦",
            album: "叶惠美",
            year: 2003,
            trackNumber: 3,
            discNumber: 1
        )
        let edited = try trackRepo.fetch(id: t1.id!)
        XCTAssertEqual(edited?.title, "晴天 (Live)")
        XCTAssertEqual(edited?.year, 2003)
        XCTAssertTrue(edited?.searchText.contains("live") ?? false)
    }

    private func makeToneWAVData(durationSeconds: Double) -> Data {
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

        for i in 0..<Int(numSamples) {
            let sample = Int16(sin(2.0 * .pi * 440.0 * Double(i) / Double(sampleRate)) * 16000.0)
            data.append(contentsOf: withUnsafeBytes(of: sample.littleEndian) { Array($0) })
        }
        return data
    }
}
