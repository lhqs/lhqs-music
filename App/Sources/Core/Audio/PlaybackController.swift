import Foundation
import Observation

public enum PlaybackStatus: Equatable, Sendable {
    case stopped
    case loading
    case playing
    case paused
}

@Observable
@MainActor
public final class PlaybackController {
    public private(set) var currentTrack: TrackRow?
    public private(set) var status: PlaybackStatus = .stopped
    public private(set) var currentTime: Double = 0
    /// Whole-second throttled playback time for seek bars & MM:SS labels (1Hz during playback, instant on seek/track change).
    public private(set) var uiProgressTime: Double = 0
    public private(set) var duration: Double = 0
    public private(set) var volume: Float = 1.0
    public private(set) var lastError: String?

    // Centralized lyrics & active-line state: only mutates when the active lyric line
    // actually changes (every ~3-5s), preventing MenuBar & ImmersivePlayer from re-rendering at 4Hz!
    public private(set) var currentLyrics: ParsedLyrics?
    public private(set) var activeLyricIndex: Int?
    public private(set) var activeLyricText: String?

    public var isGaplessEnabled: Bool = true
    public var isFadeEnabled: Bool = true {
        didSet { engine.setFadeEnabled(isFadeEnabled) }
    }
    public var isReplayGainEnabled: Bool = true {
        didSet {
            if !isReplayGainEnabled {
                engine.setReplayGainMultiplier(1.0)
            }
        }
    }

    public var onRequestNextTrack: (() -> Void)?
    public var onRequestPreviousTrack: (() -> Void)?
    public var onGaplessAdvanced: ((Double) -> Void)?
    public var onStateChanged: (() -> Void)?
    public var onControlsChanged: (() -> Void)?

    private let engine: any AudioEngineProtocol
    private var loadGeneration: UInt64 = 0
    private var pollingTask: Task<Void, Never>?
    private var lyricsTask: Task<Void, Never>?
    private var loadedLyricsTrackId: Int64?

    public init(engine: any AudioEngineProtocol = AVFoundationAudioEngine()) {
        self.engine = engine
        engine.setFadeEnabled(isFadeEnabled)
        engine.setCallbacks(
            onCompleted: { [weak self] in
                Task { @MainActor [weak self] in
                    self?.handleTrackCompleted()
                }
            },
            onGaplessTransition: { [weak self] _, duration in
                Task { @MainActor [weak self] in
                    self?.onGaplessAdvanced?(duration)
                }
            },
            onError: { [weak self] message in
                Task { @MainActor [weak self] in
                    self?.handleEngineError(message)
                }
            }
        )
    }

    public func play(track: TrackRow, startTime: Double = 0, nextTrack: TrackRow? = nil) {
        loadGeneration &+= 1
        let generation = loadGeneration

        stopPolling()
        currentTrack = track
        currentTime = max(0, startTime)
        uiProgressTime = currentTime
        duration = track.duration
        status = .loading
        lastError = nil
        engine.setReplayGainMultiplier(1.0)
        loadLyricsIfNeeded(for: track)

        let url = URL(fileURLWithPath: track.fullPath)
        let replayGainEnabled = isReplayGainEnabled

        // Start audio engine IMMEDIATELY without blocking on ReplayGain metadata I/O!
        Task { [weak self] in
            guard let self else { return }
            do {
                if replayGainEnabled {
                    Task.detached(priority: .utility) { [weak self] in
                        if let db = await ReplayGainLoader.loadGainDecibels(for: url) {
                            let mult = ReplayGainParser.linearMultiplier(fromDecibels: db)
                            await MainActor.run { [weak self] in
                                guard let self, self.loadGeneration == generation, self.isReplayGainEnabled else { return }
                                self.engine.setReplayGainMultiplier(mult)
                            }
                        }
                    }
                }

                let loadedDuration = try await self.engine.loadAndPlay(url: url, startTime: startTime)
                guard self.loadGeneration == generation else { return }
                self.duration = loadedDuration > 0 ? loadedDuration : track.duration
                self.status = .playing
                self.syncActiveLyric(at: self.currentTime)
                self.startPolling()
                self.preScheduleNextTrack(nextTrack)
                self.onStateChanged?()
            } catch {
                guard self.loadGeneration == generation else { return }
                self.status = .stopped
                self.lastError = error.localizedDescription
            }
        }
    }

    public func applyGaplessTransition(to track: TrackRow, duration newDuration: Double, nextTrack: TrackRow?) {
        currentTrack = track
        currentTime = 0
        uiProgressTime = 0
        duration = newDuration > 0 ? newDuration : track.duration
        status = .playing
        loadLyricsIfNeeded(for: track)
        startPolling()
        preScheduleNextTrack(nextTrack)

        if isReplayGainEnabled {
            let expectedId = track.id
            let url = URL(fileURLWithPath: track.fullPath)
            Task.detached(priority: .utility) { [weak self] in
                let db = await ReplayGainLoader.loadGainDecibels(for: url)
                await MainActor.run { [weak self] in
                    guard let self, self.currentTrack?.id == expectedId else { return }
                    if let db, self.isReplayGainEnabled {
                        self.engine.setReplayGainMultiplier(ReplayGainParser.linearMultiplier(fromDecibels: db))
                    } else {
                        self.engine.setReplayGainMultiplier(1.0)
                    }
                }
            }
        } else {
            engine.setReplayGainMultiplier(1.0)
        }
        onStateChanged?()
    }

    public func preScheduleNextTrack(_ track: TrackRow?) {
        guard isGaplessEnabled, status == .playing, let track else {
            engine.preScheduleNext(url: nil)
            return
        }
        engine.preScheduleNext(url: URL(fileURLWithPath: track.fullPath))
    }

    public func restorePaused(track: TrackRow, position: Double, volume: Float) {
        loadGeneration &+= 1
        let generation = loadGeneration

        stopPolling()
        let clampedVol = max(0, min(1, volume))
        self.volume = clampedVol
        engine.setVolume(clampedVol)
        currentTrack = track
        duration = track.duration
        currentTime = max(0, min(position, max(track.duration, 0)))
        uiProgressTime = currentTime
        status = .paused
        lastError = nil
        loadLyricsIfNeeded(for: track)

        let url = URL(fileURLWithPath: track.fullPath)
        Task { [weak self] in
            guard let self else { return }
            if let loadedDuration = try? await self.engine.preparePaused(url: url, startTime: self.currentTime),
               self.loadGeneration == generation {
                if loadedDuration > 0 {
                    self.duration = loadedDuration
                    self.currentTime = min(self.currentTime, loadedDuration)
                    self.uiProgressTime = self.currentTime
                    self.syncActiveLyric(at: self.currentTime)
                }
            }
        }
    }

    public func togglePlayPause() {
        switch status {
        case .playing:
            pause()
        case .paused:
            resume()
        case .stopped, .loading:
            if let currentTrack {
                play(track: currentTrack)
            }
        }
    }

    public func pause() {
        guard status == .playing else { return }
        engine.pause()
        status = .paused
        stopPolling()
        onStateChanged?()
    }

    public func resume() {
        guard status == .paused else { return }
        engine.play()
        status = .playing
        startPolling()
        onStateChanged?()
    }

    public func stop() {
        loadGeneration &+= 1
        stopPolling()
        engine.stop()
        status = .stopped
        currentTime = 0
        uiProgressTime = 0
        syncActiveLyric(at: 0)
        onStateChanged?()
    }

    public func seek(to seconds: Double) {
        let clamped = max(0, min(seconds, duration))
        currentTime = clamped
        uiProgressTime = clamped
        syncActiveLyric(at: clamped)
        engine.seek(to: clamped)
        onStateChanged?()
    }

    public func setVolume(_ value: Float) {
        let clamped = max(0, min(1, value))
        guard abs(clamped - volume) > 0.0001 else { return }
        volume = clamped
        engine.setVolume(clamped)
        if let onControlsChanged {
            onControlsChanged()
        } else {
            onStateChanged?()
        }
    }

    public func nextTrack() {
        onRequestNextTrack?()
    }

    public func previousTrack() {
        if currentTime > 3.0, let currentTrack {
            play(track: currentTrack, startTime: 0)
        } else {
            onRequestPreviousTrack?()
        }
    }

    private func loadLyricsIfNeeded(for track: TrackRow) {
        if loadedLyricsTrackId == track.id {
            syncActiveLyric(at: currentTime)
            return
        }
        lyricsTask?.cancel()
        loadedLyricsTrackId = track.id
        currentLyrics = nil
        activeLyricIndex = nil
        activeLyricText = nil

        let trackId = track.id
        let url = URL(fileURLWithPath: track.fullPath)
        lyricsTask = Task { [weak self] in
            let parsed = await LyricsLoader.loadLyrics(for: url)
            guard !Task.isCancelled, let self, self.currentTrack?.id == trackId else { return }
            self.currentLyrics = parsed
            self.syncActiveLyric(at: self.currentTime)
        }
    }

    private func syncActiveLyric(at time: Double) {
        guard let lyrics = currentLyrics, lyrics.isSynced else {
            if activeLyricIndex != nil { activeLyricIndex = nil }
            if activeLyricText != nil { activeLyricText = nil }
            return
        }
        let newIdx = lyrics.activeLineIndex(at: time)
        if newIdx != activeLyricIndex {
            activeLyricIndex = newIdx
            let rawText: String? = {
                guard let idx = newIdx, lyrics.lines.indices.contains(idx) else { return nil }
                let trimmed = lyrics.lines[idx].text.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : trimmed
            }()
            if rawText != activeLyricText {
                activeLyricText = rawText
            }
        }
    }

    private func handleTrackCompleted() {
        stopPolling()
        status = .stopped
        currentTime = duration
        uiProgressTime = duration
        onRequestNextTrack?()
    }

    private func handleEngineError(_ message: String) {
        stopPolling()
        status = .stopped
        lastError = message
    }

    private func startPolling() {
        stopPolling()
        pollingTask = Task { [weak self] in
            var tickCount = 0
            while !Task.isCancelled {
                // 333ms (3Hz) gives crisp seek bar + lyric timing with 25% fewer wakeups
                try? await Task.sleep(for: .milliseconds(333))
                guard !Task.isCancelled, let self, self.status == .playing else { break }
                let pos = await self.engine.currentPosition()
                if self.status == .playing {
                    let clamped = min(pos, self.duration)
                    if abs(clamped - self.currentTime) >= 0.08 {
                        self.currentTime = clamped
                        self.syncActiveLyric(at: clamped)
                        if Int(clamped.rounded(.down)) != Int(self.uiProgressTime.rounded(.down)) {
                            self.uiProgressTime = clamped
                        }
                    }
                    tickCount += 1
                    // Persist progress periodically every ~15s (off main thread via onControlsChanged)
                    if tickCount % 45 == 0 {
                        if let onControlsChanged = self.onControlsChanged {
                            onControlsChanged()
                        } else {
                            self.onStateChanged?()
                        }
                    }
                }
            }
        }
    }

    private func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
    }
}
