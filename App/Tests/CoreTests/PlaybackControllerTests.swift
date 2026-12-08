import XCTest
@testable import Core

private final class MockAudioEngine: AudioEngineProtocol, @unchecked Sendable {
    private let lock = NSLock()
    var onCompleted: (@Sendable () -> Void)?
    var onGaplessTransition: (@Sendable (URL, Double) -> Void)?
    var onError: (@Sendable (String) -> Void)?
    var loadedURLs: [URL] = []
    var lastSeekSeconds: Double?
    var lastVolume: Float?
    var isPlaying = false
    var simulatedPosition: Double = 0

    func setCallbacks(
        onCompleted: (@Sendable () -> Void)?,
        onGaplessTransition: (@Sendable (URL, Double) -> Void)?,
        onError: (@Sendable (String) -> Void)?
    ) {
        lock.withLock {
            self.onCompleted = onCompleted
            self.onGaplessTransition = onGaplessTransition
            self.onError = onError
        }
    }

    func loadAndPlay(url: URL, startTime: Double) async throws -> Double {
        try await Task.sleep(for: .milliseconds(10))
        lock.withLock {
            loadedURLs.append(url)
            simulatedPosition = startTime
            isPlaying = true
        }
        return 180.0
    }

    func preparePaused(url: URL, startTime: Double) async throws -> Double {
        lock.withLock {
            loadedURLs.append(url)
            simulatedPosition = startTime
            isPlaying = false
        }
        return 180.0
    }

    func preScheduleNext(url: URL?) {}
    func play() { lock.withLock { isPlaying = true } }
    func pause() { lock.withLock { isPlaying = false } }
    func stop() { lock.withLock { isPlaying = false; simulatedPosition = 0 } }
    func seek(to seconds: Double) { lock.withLock { lastSeekSeconds = seconds; simulatedPosition = seconds } }
    func setVolume(_ volume: Float) { lock.withLock { lastVolume = volume } }
    func setReplayGainMultiplier(_ multiplier: Float) {}
    func setFadeEnabled(_ enabled: Bool) {}
    func currentPosition() async -> Double { lock.withLock { simulatedPosition } }

    func simulateCompletion() {
        let cb = lock.withLock { onCompleted }
        cb?()
    }
}

final class PlaybackControllerTests: XCTestCase {
    private func makeTrack(id: Int64, title: String) -> TrackRow {
        TrackRow(
            id: id,
            title: title,
            artist: "Tester",
            album: "Test Album",
            duration: 180.0,
            artworkHash: nil,
            dateAdded: Date(),
            rootPath: "/tmp",
            relativePath: "\(title).mp3",
            fileExtension: "mp3",
            sampleRate: 44100
        )
    }

    @MainActor
    func testPlaybackControllerStateMachineAndRapidSwitch() async throws {
        let mock = MockAudioEngine()
        let controller = PlaybackController(engine: mock)

        var nextRequested = 0
        controller.onRequestNextTrack = { nextRequested += 1 }

        // Rapidly switch 10 times; only the last track should win
        for i in 1...10 {
            controller.play(track: makeTrack(id: Int64(i), title: "Track\(i)"))
        }

        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(controller.currentTrack?.id, 10)
        XCTAssertEqual(controller.status, .playing)
        XCTAssertEqual(controller.duration, 180.0)

        controller.togglePlayPause()
        XCTAssertEqual(controller.status, .paused)
        XCTAssertFalse(mock.isPlaying)

        controller.togglePlayPause()
        XCTAssertEqual(controller.status, .playing)
        XCTAssertTrue(mock.isPlaying)

        controller.seek(to: 999)
        XCTAssertEqual(controller.currentTime, 180.0)
        XCTAssertEqual(mock.lastSeekSeconds, 180.0)

        controller.setVolume(1.5)
        XCTAssertEqual(controller.volume, 1.0)

        mock.simulateCompletion()
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(nextRequested, 1)
    }

    func testRealAudioEngineNearEndBoundaryGuard() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lhqs-engine-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let wavURL = tempDir.appendingPathComponent("tone.wav")
        try makeMinimalWAVData(durationSeconds: 0.5).write(to: wavURL)

        let engine = AVFoundationAudioEngine()
        let completed = expectation(description: "Near-end boundary triggers completion")
        engine.setCallbacks(
            onCompleted: { completed.fulfill() },
            onGaplessTransition: nil,
            onError: { err in XCTFail("Unexpected engine error: \(err)") }
        )

        let dur = try await engine.loadAndPlay(url: wavURL, startTime: 0.499)
        XCTAssertGreaterThan(dur, 0.4)
        await fulfillment(of: [completed], timeout: 2.0)
        engine.stop()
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
