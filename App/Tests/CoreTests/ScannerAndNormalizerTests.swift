import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Core

final class ScannerAndNormalizerTests: XCTestCase {
    func testTextNormalizer() {
        XCTAssertEqual(TextNormalizer.normalize("  Ｈｅｌｌｏ   Ｗｏｒｌｄ "), "hello world")
        XCTAssertEqual(TextNormalizer.normalize("葉惠美"), "叶惠美")
        XCTAssertEqual(TextNormalizer.normalize("周杰倫 - 晴天"), "周杰伦 - 晴天")

        let search = TextNormalizer.buildSearchText(title: "晴天", artist: "周杰倫", album: "葉惠美")
        XCTAssertTrue(search.contains("晴天"))
        XCTAssertTrue(search.contains("周杰伦"))
        XCTAssertTrue(search.contains("叶惠美"))
        XCTAssertTrue(search.contains("qt"))
        XCTAssertTrue(search.contains("zjl"))
    }

    func testAudioFileClassifier() {
        XCTAssertEqual(AudioFileClassifier.classify(extension: "MP3"), .supportedAudio)
        XCTAssertEqual(AudioFileClassifier.classify(extension: "flac"), .supportedAudio)
        XCTAssertEqual(AudioFileClassifier.classify(extension: "m4a"), .supportedAudio)
        XCTAssertEqual(AudioFileClassifier.classify(extension: "ncm"), .encrypted(format: "ncm"))
        XCTAssertEqual(AudioFileClassifier.classify(extension: "qmcflac"), .encrypted(format: "qmcflac"))
        XCTAssertEqual(AudioFileClassifier.classify(extension: "ape"), .unsupportedAudio(format: "ape"))
        XCTAssertEqual(AudioFileClassifier.classify(extension: "lrc"), .ignored)
        XCTAssertEqual(AudioFileClassifier.classify(extension: "jpg"), .ignored)
        XCTAssertEqual(AudioFileClassifier.classify(extension: "tmp"), .ignored)
    }

    func testArtworkCacheDeduplicationAndSidecarFallback() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lhqs-artwork-test-\(UUID().uuidString)", isDirectory: true)
        let cacheDir = tempDir.appendingPathComponent("cache", isDirectory: true)
        let albumDir = tempDir.appendingPathComponent("album", isDirectory: true)
        try FileManager.default.createDirectory(at: albumDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cache = try ArtworkCache(cacheDirectory: cacheDir)
        let imgData = try makeTestJPEGData()

        let hash1 = await cache.storeArtwork(embeddedData: imgData, trackURL: albumDir.appendingPathComponent("01.mp3"))
        let hash2 = await cache.storeArtwork(embeddedData: imgData, trackURL: albumDir.appendingPathComponent("02.mp3"))
        XCTAssertNotNil(hash1)
        XCTAssertEqual(hash1, hash2)

        let cachedFiles = try FileManager.default.contentsOfDirectory(atPath: cacheDir.path)
        XCTAssertEqual(cachedFiles.count, 1)

        // Sidecar fallback
        let coverURL = albumDir.appendingPathComponent("cover.jpg")
        try imgData.write(to: coverURL)
        let hash3 = await cache.storeArtwork(embeddedData: nil, trackURL: albumDir.appendingPathComponent("03.mp3"))
        XCTAssertEqual(hash3, hash1)
    }

    func testLibraryScannerEndToEnd() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lhqs-scanner-test-\(UUID().uuidString)", isDirectory: true)
        let musicDir = tempDir.appendingPathComponent("music", isDirectory: true)
        let cacheDir = tempDir.appendingPathComponent("cache", isDirectory: true)
        try FileManager.default.createDirectory(at: musicDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 1. Valid WAV file with "Artist - Title" filename
        let wavURL = musicDir.appendingPathComponent("周杰伦 - 晴天.wav")
        try makeMinimalWAVData(durationSeconds: 0.2).write(to: wavURL)

        // 2. Sidecar cover.jpg
        try makeTestJPEGData().write(to: musicDir.appendingPathComponent("cover.jpg"))

        // 3. 0-byte corrupted mp3
        try Data().write(to: musicDir.appendingPathComponent("broken.mp3"))

        // 4. Encrypted .ncm
        try Data([0x43, 0x54, 0x45, 0x4E]).write(to: musicDir.appendingPathComponent("song.ncm"))

        // 5. Ignored .lrc
        try Data("[00:00.00]test".utf8).write(to: musicDir.appendingPathComponent("周杰伦 - 晴天.lrc"))

        let db = try DatabaseManager(inMemory: true)
        let rootRepo = ScanRootRepository(db: db)
        let trackRepo = TrackRepository(db: db)
        let fileRepo = AudioFileRepository(db: db)
        let cache = try ArtworkCache(cacheDirectory: cacheDir)
        let scanner = LibraryScanner(db: db, artworkCache: cache)

        let root = try rootRepo.upsert(path: musicDir.path)
        let progress = try await scanner.scan(root: root)

        XCTAssertTrue(progress.isFinished)
        XCTAssertEqual(progress.importedCount, 1)
        XCTAssertEqual(progress.issueCount, 2)

        let tracks = try trackRepo.fetchAll()
        XCTAssertEqual(tracks.count, 1)
        XCTAssertEqual(tracks[0].title, "晴天")
        XCTAssertEqual(tracks[0].artist, "周杰伦")
        XCTAssertNotNil(tracks[0].artworkHash)
        XCTAssertTrue(tracks[0].searchText.contains("晴天"))
        XCTAssertTrue(tracks[0].searchText.contains("周杰伦"))
        XCTAssertTrue(tracks[0].searchText.contains("qt"))

        let issues = try fileRepo.fetchIssues(scanRootId: root.id!)
        XCTAssertEqual(issues.count, 2)
        XCTAssertTrue(issues.contains { $0.relativePath == "broken.mp3" && $0.status == .corrupted })
        XCTAssertTrue(issues.contains { $0.relativePath == "song.ncm" && $0.status == .unsupported })

        // Re-scan after removing song.ncm -> marked missing
        try FileManager.default.removeItem(at: musicDir.appendingPathComponent("song.ncm"))
        _ = try await scanner.scan(root: root)
        let issuesAfter = try fileRepo.fetchIssues(scanRootId: root.id!)
        XCTAssertTrue(issuesAfter.contains { $0.relativePath == "song.ncm" && $0.status == .missing })
    }

    private func makeTestJPEGData() throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: 16,
            height: 16,
            bitsPerComponent: 8,
            bytesPerRow: 16 * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw XCTSkip("Unable to create CGContext")
        }
        ctx.setFillColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        guard let image = ctx.makeImage() else {
            throw XCTSkip("Unable to create CGImage")
        }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw XCTSkip("Unable to create CGImageDestination")
        }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
        return out as Data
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
