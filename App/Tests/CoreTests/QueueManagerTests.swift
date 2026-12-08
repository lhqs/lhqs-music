import XCTest
@testable import Core

@MainActor
final class QueueManagerTests: XCTestCase {
    private func makeTrack(id: Int64, title: String) -> TrackRow {
        TrackRow(
            id: id,
            title: title,
            artist: "Tester",
            album: "Album",
            duration: 120,
            artworkHash: nil,
            dateAdded: Date(),
            rootPath: "/tmp",
            relativePath: "\(title).mp3",
            fileExtension: "mp3",
            sampleRate: 44100
        )
    }

    func testSequentialRepeatAndDuplicateQueueItems() {
        let queue = QueueManager()
        let t1 = makeTrack(id: 1, title: "One")
        let t2 = makeTrack(id: 2, title: "Two")

        let first = queue.replaceQueue(with: [t1, t2], startAt: 0)
        XCTAssertEqual(first?.id, 1)

        // Allow duplicates with distinct QueueItem IDs
        queue.enqueue(t1)
        XCTAssertEqual(queue.items.count, 3)
        XCTAssertNotEqual(queue.items[0].id, queue.items[2].id)

        // Sequential advance
        XCTAssertEqual(queue.nextTrack(isAutoAdvance: true)?.id, 2)
        XCTAssertEqual(queue.nextTrack(isAutoAdvance: true)?.id, 1)
        XCTAssertNil(queue.nextTrack(isAutoAdvance: true))

        // Repeat All wraps around
        queue.setPlayMode(.repeatAll)
        XCTAssertEqual(queue.nextTrack(isAutoAdvance: true)?.id, 1)

        // Repeat One: auto advance replays current, manual next advances
        queue.setPlayMode(.repeatOne)
        XCTAssertEqual(queue.nextTrack(isAutoAdvance: true)?.id, 1)
        XCTAssertEqual(queue.nextTrack(isAutoAdvance: false)?.id, 2)
    }

    func testShuffleAndRemoval() {
        let queue = QueueManager()
        let tracks = (1...5).map { makeTrack(id: Int64($0), title: "T\($0)") }
        _ = queue.replaceQueue(with: tracks, startAt: 2)
        queue.setPlayMode(.shuffle)

        var visited: Set<Int64> = [3]
        for _ in 0..<4 {
            if let next = queue.nextTrack(isAutoAdvance: true) {
                visited.insert(next.id)
            }
        }
        XCTAssertEqual(visited.count, 5)

        // Remove item before currentIndex
        _ = queue.replaceQueue(with: tracks, startAt: 2) // current is id 3
        let removeBefore = queue.remove(at: 0)
        XCTAssertFalse(removeBefore.removedCurrent)
        XCTAssertEqual(queue.currentTrack?.id, 3)
        XCTAssertEqual(queue.currentIndex, 1)

        // Remove current item
        let removeCurrent = queue.remove(at: 1)
        XCTAssertTrue(removeCurrent.removedCurrent)
        XCTAssertEqual(removeCurrent.nextTrack?.id, 4)

        queue.clear()
        XCTAssertTrue(queue.items.isEmpty)
        XCTAssertNil(queue.currentIndex)
    }
}
