import Foundation
import Observation

@Observable
@MainActor
public final class PlayerCoordinator {
    public let playback: PlaybackController
    public let queue: QueueManager
    private let historyRepo: PlayHistoryRepository?
    private let stateRepo: PlaybackStateRepository?
    private let trackRepo: TrackRepository?
    public var onHistoryRecorded: (() -> Void)?

    public init(
        playback: PlaybackController = PlaybackController(),
        queue: QueueManager = QueueManager(),
        historyRepo: PlayHistoryRepository? = nil,
        stateRepo: PlaybackStateRepository? = nil,
        trackRepo: TrackRepository? = nil
    ) {
        self.playback = playback
        self.queue = queue
        self.historyRepo = historyRepo
        self.stateRepo = stateRepo
        self.trackRepo = trackRepo

        playback.onRequestNextTrack = { [weak self] in
            self?.handleAutoNext()
        }
        playback.onRequestPreviousTrack = { [weak self] in
            self?.playPrevious()
        }
        playback.onGaplessAdvanced = { [weak self] duration in
            self?.handleGaplessAdvanced(duration: duration)
        }
        playback.onStateChanged = { [weak self] in
            self?.saveState()
        }
    }

    public func restoreLastState() {
        guard let stateRepo, let trackRepo,
              let saved = try? stateRepo.load() else { return }

        playback.setVolume(Float(saved.volume))

        guard let queueData = saved.queueTrackIdsJson.data(using: .utf8),
              let trackIds = try? JSONDecoder().decode([Int64].self, from: queueData),
              !trackIds.isEmpty else {
            queue.setPlayMode(saved.playMode)
            return
        }

        let allRows = (try? trackRepo.fetchTrackRows()) ?? []
        let rowById = Dictionary(uniqueKeysWithValues: allRows.map { ($0.id, $0) })
        let restoredTracks = trackIds.compactMap { rowById[$0] }
        guard !restoredTracks.isEmpty else {
            queue.setPlayMode(saved.playMode)
            return
        }

        var restoredIndex: Int?
        if let currentId = saved.currentTrackId {
            restoredIndex = restoredTracks.firstIndex { $0.id == currentId }
        }

        var restoredShuffle: [Int]?
        if let shuffleJson = saved.shuffledTrackIdsJson,
           let shuffleData = shuffleJson.data(using: .utf8),
           let indices = try? JSONDecoder().decode([Int].self, from: shuffleData) {
            restoredShuffle = indices
        }

        queue.restore(
            tracks: restoredTracks,
            currentIndex: restoredIndex,
            playMode: saved.playMode,
            shuffleOrder: restoredShuffle
        )

        if let currentTrack = queue.currentTrack {
            playback.restorePaused(
                track: currentTrack,
                position: saved.positionSeconds,
                volume: Float(saved.volume)
            )
        }
    }

    public func saveState() {
        guard let stateRepo else { return }
        let trackIds = queue.items.map(\.track.id)
        let queueJson = (try? String(data: JSONEncoder().encode(trackIds), encoding: .utf8)) ?? "[]"
        let shuffleJson = (try? String(data: JSONEncoder().encode(queue.currentShuffleOrder), encoding: .utf8))

        let record = PlaybackStateRecord(
            id: 1,
            currentTrackId: playback.currentTrack?.id ?? queue.currentTrack?.id,
            positionSeconds: playback.currentTime,
            volume: Double(playback.volume),
            playMode: queue.playMode,
            queueTrackIdsJson: queueJson,
            shuffledTrackIdsJson: shuffleJson,
            updatedAt: Date()
        )
        try? stateRepo.save(record)
    }

    public func cyclePlayMode() {
        queue.cyclePlayMode()
        playback.preScheduleNextTrack(queue.peekNextTrack(isAutoAdvance: true))
        saveState()
    }

    public func playAll(_ tracks: [TrackRow], startingAt index: Int = 0) {
        guard let track = queue.replaceQueue(with: tracks, startAt: index) else { return }
        startPlayback(track)
    }

    public func enqueue(_ track: TrackRow) {
        let wasEmpty = queue.items.isEmpty
        queue.enqueue(track)
        if wasEmpty, let first = queue.currentTrack {
            startPlayback(first)
        } else {
            saveState()
        }
    }

    public func playNext() {
        guard let next = queue.nextTrack(isAutoAdvance: false) else {
            playback.stop()
            saveState()
            return
        }
        startPlayback(next)
    }

    public func playPrevious() {
        guard let prev = queue.previousTrack() else { return }
        startPlayback(prev)
    }

    public func jumpToQueueIndex(_ index: Int) {
        guard let track = queue.jumpTo(index: index) else { return }
        startPlayback(track)
    }

    public func removeFromQueue(at index: Int) {
        let result = queue.remove(at: index)
        if result.removedCurrent {
            if let next = result.nextTrack {
                startPlayback(next)
            } else {
                playback.stop()
                saveState()
            }
        } else {
            saveState()
        }
    }

    public func clearQueue() {
        queue.clear()
        playback.stop()
        saveState()
    }

    private func handleAutoNext() {
        guard let next = queue.nextTrack(isAutoAdvance: true) else {
            playback.stop()
            saveState()
            return
        }
        startPlayback(next)
    }

    private func startPlayback(_ track: TrackRow) {
        let upcoming = queue.peekNextTrack(isAutoAdvance: true)
        playback.play(track: track, nextTrack: upcoming)
        if let historyRepo {
            try? historyRepo.recordPlay(trackId: track.id)
            onHistoryRecorded?()
        }
        saveState()
    }

    private func handleGaplessAdvanced(duration: Double) {
        guard let track = queue.nextTrack(isAutoAdvance: true) else { return }
        let upcoming = queue.peekNextTrack(isAutoAdvance: true)
        playback.applyGaplessTransition(to: track, duration: duration, nextTrack: upcoming)
        if let historyRepo {
            try? historyRepo.recordPlay(trackId: track.id)
            onHistoryRecorded?()
        }
        saveState()
    }
}
