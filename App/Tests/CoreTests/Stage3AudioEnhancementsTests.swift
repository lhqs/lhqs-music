import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Core

final class Stage3AudioEnhancementsTests: XCTestCase {
    func testMediaRemoteArtworkHandlerSafeOffMainThread() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lhqs-art-remote-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let jpgURL = tempDir.appendingPathComponent("cover.jpg")
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 64,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let cgImg = try XCTUnwrap(ctx.makeImage())
        let out = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cgImg, nil)
        CGImageDestinationFinalize(dest)
        try (out as Data).write(to: jpgURL)

        let artwork = try XCTUnwrap(MediaRemoteController.makeArtwork(from: jpgURL))

        let renderedOnBg = expectation(description: "Artwork rendered on background queue")
        DispatchQueue.global(qos: .userInitiated).async {
            let img = artwork.image(at: CGSize(width: 64, height: 64))
            XCTAssertNotNil(img)
            renderedOnBg.fulfill()
        }
        await fulfillment(of: [renderedOnBg], timeout: 2.0)
    }

    func testReplayGainParserAndMultiplier() {
        XCTAssertEqual(ReplayGainParser.parseDecibels("-6.52 dB") ?? 0, -6.52, accuracy: 0.001)
        XCTAssertEqual(ReplayGainParser.parseDecibels("+2.0 dB") ?? 0, 2.0, accuracy: 0.001)
        XCTAssertNil(ReplayGainParser.parseDecibels("invalid"))

        let multMinus6 = ReplayGainParser.linearMultiplier(fromDecibels: -6.0)
        XCTAssertEqual(multMinus6, 0.501, accuracy: 0.01)

        let multZero = ReplayGainParser.linearMultiplier(fromDecibels: 0.0)
        XCTAssertEqual(multZero, 1.0, accuracy: 0.001)
    }

    func testGaplessPreSchedulingTransition() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lhqs-gapless-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let wav1 = tempDir.appendingPathComponent("part1.wav")
        let wav2 = tempDir.appendingPathComponent("part2.wav")
        try makeMinimalWAVData(durationSeconds: 0.15).write(to: wav1)
        try makeMinimalWAVData(durationSeconds: 0.15).write(to: wav2)

        let engine = AVFoundationAudioEngine()
        engine.setFadeEnabled(false)
        let gaplessFired = expectation(description: "Gapless transition fired")
        let secondCompleted = expectation(description: "Second track completed")

        engine.setCallbacks(
            onCompleted: {
                secondCompleted.fulfill()
            },
            onGaplessTransition: { url, dur in
                XCTAssertEqual(url.lastPathComponent, "part2.wav")
                XCTAssertGreaterThan(dur, 0.1)
                gaplessFired.fulfill()
            },
            onError: { err in
                XCTFail("Unexpected error: \(err)")
            }
        )

        _ = try await engine.loadAndPlay(url: wav1, startTime: 0)
        engine.preScheduleNext(url: wav2)

        await fulfillment(of: [gaplessFired, secondCompleted], timeout: 3.0, enforceOrder: true)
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
