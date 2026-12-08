import XCTest
@testable import Core

final class LrcParserTests: XCTestCase {
    func testSyncedLrcParsingOffsetAndActiveLine() {
        let lrc = """
        [ti:晴天]
        [ar:周杰伦]
        [offset:500]
        [00:10.00][01:00.50]故事的小黄花
        [00:15.250]从出生那年就飘着
        """

        let parsed = LrcParser.parse(lrc)
        XCTAssertTrue(parsed.isSynced)
        XCTAssertEqual(parsed.lines.count, 3)

        // offset 500ms -> -0.5s
        XCTAssertEqual(parsed.lines[0].time ?? -1, 9.5, accuracy: 0.01)
        XCTAssertEqual(parsed.lines[0].text, "故事的小黄花")
        XCTAssertEqual(parsed.lines[1].time ?? -1, 14.75, accuracy: 0.01)
        XCTAssertEqual(parsed.lines[2].time ?? -1, 60.0, accuracy: 0.01)

        XCTAssertNil(parsed.activeLineIndex(at: 2.0))
        XCTAssertEqual(parsed.activeLineIndex(at: 10.0), 0)
        XCTAssertEqual(parsed.activeLineIndex(at: 16.0), 1)
        XCTAssertEqual(parsed.activeLineIndex(at: 61.0), 2)
    }

    func testPlainLyricsFallback() {
        let plain = """
        第一行歌词
        第二行歌词
        """
        let parsed = LrcParser.parse(plain)
        XCTAssertFalse(parsed.isSynced)
        XCTAssertEqual(parsed.lines.map(\.text), ["第一行歌词", "第二行歌词"])
        XCTAssertNil(parsed.activeLineIndex(at: 5.0))
    }
}
