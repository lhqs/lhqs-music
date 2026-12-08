import Foundation
import Observation

public struct QueueItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let track: TrackRow

    public init(id: UUID = UUID(), track: TrackRow) {
        self.id = id
        self.track = track
    }
}

@Observable
@MainActor
public final class QueueManager {
    public private(set) var items: [QueueItem] = []
    public private(set) var currentIndex: Int?
    public private(set) var playMode: PlayMode = .sequential

    private var shuffleOrder: [Int] = []
    private var shufflePosition: Int = 0

    public init() {}

    public var currentItem: QueueItem? {
        guard let idx = currentIndex, items.indices.contains(idx) else { return nil }
        return items[idx]
    }

    public var currentTrack: TrackRow? {
        currentItem?.track
    }

    public var currentShuffleOrder: [Int] {
        shuffleOrder
    }

    public func restore(
        tracks: [TrackRow],
        currentIndex: Int?,
        playMode: PlayMode,
        shuffleOrder restoredShuffle: [Int]?
    ) {
        items = tracks.map { QueueItem(track: $0) }
        self.playMode = playMode
        if let idx = currentIndex, items.indices.contains(idx) {
            self.currentIndex = idx
        } else {
            self.currentIndex = items.isEmpty ? nil : 0
        }

        if playMode == .shuffle {
            if let restoredShuffle, restoredShuffle.count == items.count {
                self.shuffleOrder = restoredShuffle
                if let cur = self.currentIndex, let pos = restoredShuffle.firstIndex(of: cur) {
                    self.shufflePosition = pos
                } else {
                    self.shufflePosition = 0
                }
            } else {
                rebuildShuffleOrder(keepingCurrentIndex: self.currentIndex)
            }
        } else {
            self.shuffleOrder = []
            self.shufflePosition = 0
        }
    }

    @discardableResult
    public func replaceQueue(with tracks: [TrackRow], startAt index: Int = 0) -> TrackRow? {
        items = tracks.map { QueueItem(track: $0) }
        guard !items.isEmpty else {
            currentIndex = nil
            shuffleOrder = []
            shufflePosition = 0
            return nil
        }
        let clamped = max(0, min(index, items.count - 1))
        currentIndex = clamped
        if playMode == .shuffle {
            rebuildShuffleOrder(keepingCurrentIndex: clamped)
        } else {
            shuffleOrder = []
            shufflePosition = 0
        }
        return items[clamped].track
    }

    public func enqueue(_ track: TrackRow) {
        items.append(QueueItem(track: track))
        let newIdx = items.count - 1
        if playMode == .shuffle {
            shuffleOrder.append(newIdx)
        }
        if currentIndex == nil {
            currentIndex = 0
        }
    }

    @discardableResult
    public func jumpTo(index: Int) -> TrackRow? {
        guard items.indices.contains(index) else { return nil }
        currentIndex = index
        if playMode == .shuffle, let pos = shuffleOrder.firstIndex(of: index) {
            shufflePosition = pos
        }
        return items[index].track
    }

    public func remove(at index: Int) -> (removedCurrent: Bool, nextTrack: TrackRow?) {
        guard items.indices.contains(index) else { return (false, nil) }
        let wasCurrent = (index == currentIndex)
        items.remove(at: index)

        guard !items.isEmpty else {
            currentIndex = nil
            shuffleOrder = []
            shufflePosition = 0
            return (wasCurrent, nil)
        }

        if let cur = currentIndex {
            if index < cur {
                currentIndex = cur - 1
            } else if index == cur {
                currentIndex = min(cur, items.count - 1)
            }
        }
        if playMode == .shuffle {
            rebuildShuffleOrder(keepingCurrentIndex: currentIndex)
        } else {
            shuffleOrder = []
            shufflePosition = 0
        }
        let next = wasCurrent ? currentTrack : nil
        return (wasCurrent, next)
    }

    public func clear() {
        items = []
        currentIndex = nil
        shuffleOrder = []
        shufflePosition = 0
    }

    public func cyclePlayMode() {
        switch playMode {
        case .sequential: setPlayMode(.repeatAll)
        case .repeatAll: setPlayMode(.shuffle)
        case .shuffle: setPlayMode(.repeatOne)
        case .repeatOne: setPlayMode(.sequential)
        }
    }

    public func setPlayMode(_ mode: PlayMode) {
        playMode = mode
        if mode == .shuffle {
            rebuildShuffleOrder(keepingCurrentIndex: currentIndex)
        } else {
            shuffleOrder = []
            shufflePosition = 0
        }
    }

    public func peekNextTrack(isAutoAdvance: Bool) -> TrackRow? {
        guard !items.isEmpty else { return nil }
        guard let cur = currentIndex else { return items[0].track }

        switch playMode {
        case .sequential:
            let next = cur + 1
            return next < items.count ? items[next].track : nil
        case .repeatAll:
            return items[(cur + 1) % items.count].track
        case .repeatOne:
            return isAutoAdvance ? items[cur].track : items[(cur + 1) % items.count].track
        case .shuffle:
            guard shuffleOrder.count == items.count else { return nil }
            let nextPos = (shufflePosition + 1) % shuffleOrder.count
            return items[shuffleOrder[nextPos]].track
        }
    }

    public func nextTrack(isAutoAdvance: Bool) -> TrackRow? {
        guard !items.isEmpty else { return nil }
        guard let cur = currentIndex else {
            currentIndex = 0
            return items[0].track
        }

        switch playMode {
        case .sequential:
            let next = cur + 1
            guard next < items.count else { return nil }
            currentIndex = next
            return items[next].track

        case .repeatAll:
            let next = (cur + 1) % items.count
            currentIndex = next
            return items[next].track

        case .repeatOne:
            if isAutoAdvance {
                return items[cur].track
            } else {
                let next = (cur + 1) % items.count
                currentIndex = next
                return items[next].track
            }

        case .shuffle:
            if shuffleOrder.count != items.count {
                rebuildShuffleOrder(keepingCurrentIndex: cur)
            }
            let nextPos = (shufflePosition + 1) % shuffleOrder.count
            shufflePosition = nextPos
            let nextIdx = shuffleOrder[nextPos]
            currentIndex = nextIdx
            return items[nextIdx].track
        }
    }

    public func previousTrack() -> TrackRow? {
        guard !items.isEmpty else { return nil }
        guard let cur = currentIndex else {
            currentIndex = 0
            return items[0].track
        }

        switch playMode {
        case .sequential:
            let prev = max(0, cur - 1)
            currentIndex = prev
            return items[prev].track

        case .repeatAll, .repeatOne:
            let prev = (cur - 1 + items.count) % items.count
            currentIndex = prev
            return items[prev].track

        case .shuffle:
            if shuffleOrder.count != items.count {
                rebuildShuffleOrder(keepingCurrentIndex: cur)
            }
            let prevPos = (shufflePosition - 1 + shuffleOrder.count) % shuffleOrder.count
            shufflePosition = prevPos
            let prevIdx = shuffleOrder[prevPos]
            currentIndex = prevIdx
            return items[prevIdx].track
        }
    }

    private func rebuildShuffleOrder(keepingCurrentIndex current: Int?) {
        let count = items.count
        guard count > 0 else {
            shuffleOrder = []
            shufflePosition = 0
            return
        }
        var indices = Array(0..<count)
        if let current, current >= 0 && current < count {
            // O(1) swap instead of O(N) removeAll + array concatenation
            indices.swapAt(0, current)
            if count > 2 {
                indices[1..<count].shuffle()
            }
        } else {
            indices.shuffle()
        }
        shuffleOrder = indices
        shufflePosition = 0
    }
}
