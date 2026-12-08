import Foundation
import Observation
import os

@Observable
@MainActor
public final class PlayerCoordinator {
    public let playback: PlaybackController
    public let queue: QueueManager
    private let historyRepo: PlayHistoryRepository?
    private let stateRepo: PlaybackStateRepository?
    private let trackRepo: TrackRepository?
    public var onHistoryRecorded: (() -> Void)?

    private var isQueueDirty = true
    private let stateSaveQueue = DispatchQueue(label: "com.lhqs.music.state-save", qos: .utility)
    private let saveGenerationLock = OSAllocatedUnfairLock(initialState: UInt64(0))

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
        playback.onControlsChanged = { [weak self] in
            self?.saveControlsStateAsync()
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
            isQueueDirty = false
            return
        }

        // Fetch ONLY the track IDs in the saved queue instead of scanning all 10k+ tracks!
        let restoredTracks = (try? trackRepo.fetchTrackRows(ids: trackIds)) ?? []
        guard !restoredTracks.isEmpty else {
            queue.setPlayMode(saved.playMode)
            isQueueDirty = false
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
        isQueueDirty = false

        if let currentTrack = queue.currentTrack {
            playback.restorePaused(
                track: currentTrack,
                position: saved.positionSeconds,
                volume: Float(saved.volume)
            )
        }
    }

    public func saveControlsStateAsync() {
        guard let stateRepo else { return }
        if isQueueDirty {
            saveState()
            return
        }
        let gen = saveGenerationLock.withLock { val -> UInt64 in
            val &+= 1
            return val
        }
        let currentTrackId = playback.currentTrack?.id ?? queue.currentTrack?.id
        let position = playback.currentTime
        let vol = Double(playback.volume)
        let mode = queue.playMode
        let genLock = self.saveGenerationLock
        stateSaveQueue.async {
            guard genLock.withLock({ $0 == gen }) else { return }
            try? stateRepo.saveProgressAndControls(
                currentTrackId: currentTrackId,
                positionSeconds: position,
                volume: vol,
                playMode: mode
            )
        }
    }

    public func saveState() {
        guard let stateRepo else { return }
        saveGenerationLock.withLock { $0 &+= 1 }

        let currentTrackId = playback.currentTrack?.id ?? queue.currentTrack?.id
        if !isQueueDirty {
            try? stateRepo.saveProgressAndControls(
                currentTrackId: currentTrackId,
                positionSeconds: playback.currentTime,
                volume: Double(playback.volume),
                playMode: queue.playMode
            )
            return
        }

        let queueJson = Self.encodeInt64Array(queue.items.map(\.track.id))
        let shuffleJson: String? = (queue.playMode == .shuffle)
            ? Self.encodeIntArray(queue.currentShuffleOrder)
            : nil

        let record = PlaybackStateRecord(
            id: 1,
            currentTrackId: currentTrackId,
            positionSeconds: playback.currentTime,
            volume: Double(playback.volume),
            playMode: queue.playMode,
            queueTrackIdsJson: queueJson,
            shuffledTrackIdsJson: shuffleJson,
            updatedAt: Date()
        )
        try? stateRepo.save(record)
        isQueueDirty = false
    }

    public func cyclePlayMode() {
        let prevMode = queue.playMode
        queue.cyclePlayMode()
        if prevMode == .shuffle || queue.playMode == .shuffle {
            isQueueDirty = true
        }
        playback.preScheduleNextTrack(queue.peekNextTrack(isAutoAdvance: true))
        saveState()
    }

    public func playAll(_ tracks: [TrackRow], startingAt index: Int = 0) {
        guard let track = queue.replaceQueue(with: tracks, startAt: index) else { return }
        isQueueDirty = true
        startPlayback(track)
    }

    public func enqueue(_ track: TrackRow) {
        let wasEmpty = queue.items.isEmpty
        queue.enqueue(track)
        isQueueDirty = true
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
        isQueueDirty = true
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
        isQueueDirty = true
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
            let trackId = track.id
            Task.detached(priority: .utility) { [weak self] in
                try? historyRepo.recordPlay(trackId: trackId)
                await MainActor.run { [weak self] in
                    self?.onHistoryRecorded?()
                }
            }
        }
        saveState()
    }

    private func handleGaplessAdvanced(duration: Double) {
        guard let track = queue.nextTrack(isAutoAdvance: true) else { return }
        let upcoming = queue.peekNextTrack(isAutoAdvance: true)
        playback.applyGaplessTransition(to: track, duration: duration, nextTrack: upcoming)
        if let historyRepo {
            let trackId = track.id
            Task.detached(priority: .utility) { [weak self] in
                try? historyRepo.recordPlay(trackId: trackId)
                await MainActor.run { [weak self] in
                    self?.onHistoryRecorded?()
                }
            }
        }
        saveState()
    }

    private static func encodeInt64Array(_ values: [Int64]) -> String {
        guard !values.isEmpty else { return "[]" }
        var out = "["
        out.reserveCapacity(values.count * 6 + 2)
        for (i, v) in values.enumerated() {
            if i > 0 { out.append(",") }
            out.append(String(v))
        }
        out.append("]")
        return out
    }

    private static func encodeIntArray(_ values: [Int]) -> String {
        guard !values.isEmpty else { return "[]" }
        var out = "["
        out.reserveCapacity(values.count * 6 + 2)
        for (i, v) in values.enumerated() {
            if i > 0 { out.append(",") }
            out.append(String(v))
        }
        out.append("]")
        return out
    }
}
