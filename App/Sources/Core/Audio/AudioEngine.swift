import AVFoundation
import Foundation

public protocol AudioEngineProtocol: AnyObject, Sendable {
    func setCallbacks(
        onCompleted: (@Sendable () -> Void)?,
        onGaplessTransition: (@Sendable (URL, Double) -> Void)?,
        onError: (@Sendable (String) -> Void)?
    )
    func loadAndPlay(url: URL, startTime: Double) async throws -> Double
    func preparePaused(url: URL, startTime: Double) async throws -> Double
    func preScheduleNext(url: URL?)
    func play()
    func pause()
    func stop()
    func seek(to seconds: Double)
    func setVolume(_ volume: Float)
    func setReplayGainMultiplier(_ multiplier: Float)
    func setFadeEnabled(_ enabled: Bool)
    func currentPosition() async -> Double
}

public enum AudioEngineError: Error, LocalizedError {
    case fileOpenFailed(String)
    case engineStartFailed(String)

    public var errorDescription: String? {
        switch self {
        case .fileOpenFailed(let msg): return "无法打开音频文件: \(msg)"
        case .engineStartFailed(let msg): return "音频引擎启动失败: \(msg)"
        }
    }
}

public final class AVFoundationAudioEngine: AudioEngineProtocol, @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.lhqs.music.audio-engine")
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()

    private var configObserver: NSObjectProtocol?
    private var currentFile: AVAudioFile?
    private var currentURL: URL?
    private var connectedFormat: AVAudioFormat?

    private var preScheduledFile: AVAudioFile?
    private var preScheduledURL: URL?
    private var preScheduledToken: UInt64?

    private var scheduleToken: UInt64 = 0
    private var startFrameOffset: AVAudioFramePosition = 0
    private var isPlaying = false

    private var volume: Float = 1.0
    private var replayGainMultiplier: Float = 1.0
    private var fadeMultiplier: Float = 1.0
    private var isFadeEnabled = true
    private var fadeGeneration: UInt64 = 0

    private var onCompleted: (@Sendable () -> Void)?
    private var onGaplessTransition: (@Sendable (URL, Double) -> Void)?
    private var onError: (@Sendable (String) -> Void)?

    private let minRemainingFrames: AVAudioFrameCount = 512

    public init() {
        engine.attach(playerNode)
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: nil
        ) { [weak self] _ in
            self?.handleConfigurationChange()
        }
    }

    deinit {
        if let observer = configObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        engine.stop()
    }

    public func setCallbacks(
        onCompleted: (@Sendable () -> Void)?,
        onGaplessTransition: (@Sendable (URL, Double) -> Void)?,
        onError: (@Sendable (String) -> Void)?
    ) {
        queue.async { [weak self] in
            self?.onCompleted = onCompleted
            self?.onGaplessTransition = onGaplessTransition
            self?.onError = onError
        }
    }

    public func loadAndPlay(url: URL, startTime: Double = 0) async throws -> Double {
        try await withCheckedThrowingContinuation { cont in
            queue.async { [weak self] in
                guard let self else {
                    cont.resume(throwing: AudioEngineError.engineStartFailed("Engine deallocated"))
                    return
                }
                do {
                    let duration = try self.loadOnQueue(url: url, startTime: startTime, autoPlay: true)
                    cont.resume(returning: duration)
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    public func preparePaused(url: URL, startTime: Double = 0) async throws -> Double {
        try await withCheckedThrowingContinuation { cont in
            queue.async { [weak self] in
                guard let self else {
                    cont.resume(throwing: AudioEngineError.engineStartFailed("Engine deallocated"))
                    return
                }
                do {
                    let duration = try self.loadOnQueue(url: url, startTime: startTime, autoPlay: false)
                    cont.resume(returning: duration)
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    public func preScheduleNext(url: URL?) {
        queue.async { [weak self] in
            guard let self else { return }
            self.clearPreScheduledOnQueue()

            guard let url,
                  let activeFile = self.currentFile,
                  self.isPlaying else { return }

            guard let nextFile = try? AVAudioFile(forReading: url),
                  nextFile.processingFormat == activeFile.processingFormat,
                  nextFile.length > AVAudioFramePosition(self.minRemainingFrames) else {
                return
            }

            let nextToken = self.scheduleToken &+ 1
            self.preScheduledFile = nextFile
            self.preScheduledURL = url
            self.preScheduledToken = nextToken

            let frameCount = AVAudioFrameCount(min(nextFile.length, AVAudioFramePosition(AVAudioFrameCount.max)))
            self.playerNode.scheduleSegment(
                nextFile,
                startingFrame: 0,
                frameCount: frameCount,
                at: nil,
                completionCallbackType: .dataPlayedBack
            ) { [weak self] _ in
                self?.queue.async { [weak self] in
                    guard let self, self.scheduleToken == nextToken, self.isPlaying else { return }
                    self.handleSegmentFinishedOnQueue()
                }
            }
        }
    }

    public func play() {
        queue.async { [weak self] in
            guard let self, let file = self.currentFile, !self.isPlaying else { return }
            do {
                if !self.engine.isRunning {
                    self.engine.prepare()
                    try self.engine.start()
                }
                self.scheduleFromFrameOnQueue(self.startFrameOffset, file: file)
                self.startFadeInIfEnabledOnQueue()
                self.playerNode.play()
                self.isPlaying = true
            } catch {
                self.isPlaying = false
                self.onError?(error.localizedDescription)
            }
        }
    }

    public func pause() {
        queue.async { [weak self] in
            guard let self, self.isPlaying else { return }
            self.startFrameOffset = self.currentFrameOnQueue()
            self.scheduleToken &+= 1
            self.clearPreScheduledOnQueue()
            self.fadeGeneration &+= 1
            self.playerNode.stop()
            self.isPlaying = false
        }
    }

    public func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.scheduleToken &+= 1
            self.clearPreScheduledOnQueue()
            self.fadeGeneration &+= 1
            self.playerNode.stop()
            self.isPlaying = false
            self.startFrameOffset = 0
            self.currentFile = nil
            self.currentURL = nil
        }
    }

    public func seek(to seconds: Double) {
        queue.async { [weak self] in
            guard let self, let file = self.currentFile else { return }
            let sr = file.processingFormat.sampleRate
            let targetFrame = AVAudioFramePosition(max(0, seconds) * sr)
            let clamped = max(0, min(targetFrame, file.length))

            self.scheduleToken &+= 1
            self.clearPreScheduledOnQueue()
            self.playerNode.stop()
            self.startFrameOffset = clamped

            if self.isPlaying {
                if !self.engine.isRunning {
                    try? self.engine.start()
                }
                self.scheduleFromFrameOnQueue(clamped, file: file)
                self.applyEffectiveVolumeOnQueue()
                self.playerNode.play()
            }
        }
    }

    public func setVolume(_ volume: Float) {
        let clamped = max(0, min(1, volume))
        queue.async { [weak self] in
            guard let self else { return }
            self.volume = clamped
            self.applyEffectiveVolumeOnQueue()
        }
    }

    public func setReplayGainMultiplier(_ multiplier: Float) {
        let clamped = max(0.05, min(2.0, multiplier))
        queue.async { [weak self] in
            guard let self else { return }
            self.replayGainMultiplier = clamped
            self.applyEffectiveVolumeOnQueue()
        }
    }

    public func setFadeEnabled(_ enabled: Bool) {
        queue.async { [weak self] in
            self?.isFadeEnabled = enabled
            if !enabled {
                self?.fadeMultiplier = 1.0
                self?.applyEffectiveVolumeOnQueue()
            }
        }
    }

    public func currentPosition() async -> Double {
        await withCheckedContinuation { cont in
            queue.async { [weak self] in
                guard let self, let file = self.currentFile else {
                    cont.resume(returning: 0)
                    return
                }
                let frame = self.isPlaying ? self.currentFrameOnQueue() : self.startFrameOffset
                let sec = Double(frame) / file.processingFormat.sampleRate
                cont.resume(returning: max(0, sec))
            }
        }
    }

    private func loadOnQueue(url: URL, startTime: Double, autoPlay: Bool) throws -> Double {
        scheduleToken &+= 1
        clearPreScheduledOnQueue()
        fadeGeneration &+= 1
        playerNode.stop()
        isPlaying = false

        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            throw AudioEngineError.fileOpenFailed(error.localizedDescription)
        }

        let format = file.processingFormat
        if connectedFormat != format {
            if engine.isRunning {
                engine.pause()
            }
            engine.disconnectNodeOutput(playerNode)
            engine.connect(playerNode, to: engine.mainMixerNode, format: format)
            connectedFormat = format
        }

        if autoPlay && !engine.isRunning {
            do {
                engine.prepare()
                try engine.start()
            } catch {
                throw AudioEngineError.engineStartFailed(error.localizedDescription)
            }
        }

        currentFile = file
        currentURL = url

        let duration = Double(file.length) / format.sampleRate
        let startFrame = max(0, min(AVAudioFramePosition(max(0, startTime) * format.sampleRate), file.length))
        startFrameOffset = startFrame

        if autoPlay {
            isPlaying = true
            scheduleFromFrameOnQueue(startFrame, file: file)
            startFadeInIfEnabledOnQueue()
            playerNode.play()
        } else {
            fadeMultiplier = 1.0
            applyEffectiveVolumeOnQueue()
        }
        return duration
    }

    private func scheduleFromFrameOnQueue(_ startFrame: AVAudioFramePosition, file: AVAudioFile) {
        let remaining = file.length - startFrame
        guard remaining > AVAudioFramePosition(minRemainingFrames) else {
            let token = scheduleToken
            queue.async { [weak self] in
                guard let self, self.scheduleToken == token, self.isPlaying else { return }
                self.handleSegmentFinishedOnQueue()
            }
            return
        }

        let frameCount = AVAudioFrameCount(min(remaining, AVAudioFramePosition(AVAudioFrameCount.max)))
        scheduleToken &+= 1
        let token = scheduleToken

        playerNode.scheduleSegment(
            file,
            startingFrame: startFrame,
            frameCount: frameCount,
            at: nil,
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            self?.queue.async { [weak self] in
                guard let self, self.scheduleToken == token, self.isPlaying else { return }
                self.handleSegmentFinishedOnQueue()
            }
        }
    }

    private func handleSegmentFinishedOnQueue() {
        if let nextFile = preScheduledFile,
           let nextURL = preScheduledURL,
           let nextToken = preScheduledToken {
            let currentRenderedFrames = currentFile?.length ?? 0
            currentFile = nextFile
            currentURL = nextURL
            startFrameOffset = -currentRenderedFrames
            scheduleToken = nextToken

            preScheduledFile = nil
            preScheduledURL = nil
            preScheduledToken = nil

            let nextDuration = Double(nextFile.length) / nextFile.processingFormat.sampleRate
            onGaplessTransition?(nextURL, nextDuration)
            return
        }

        isPlaying = false
        onCompleted?()
    }

    private func clearPreScheduledOnQueue() {
        preScheduledFile = nil
        preScheduledURL = nil
        preScheduledToken = nil
    }

    private func startFadeInIfEnabledOnQueue() {
        fadeGeneration &+= 1
        let gen = fadeGeneration
        guard isFadeEnabled else {
            fadeMultiplier = 1.0
            applyEffectiveVolumeOnQueue()
            return
        }

        fadeMultiplier = 0.05
        applyEffectiveVolumeOnQueue()

        let steps = 6
        let stepInterval = 0.02
        for step in 1...steps {
            queue.asyncAfter(deadline: .now() + stepInterval * Double(step)) { [weak self] in
                guard let self, self.fadeGeneration == gen, self.isPlaying else { return }
                self.fadeMultiplier = Float(step) / Float(steps)
                self.applyEffectiveVolumeOnQueue()
            }
        }
    }

    private func applyEffectiveVolumeOnQueue() {
        playerNode.volume = min(1.0, max(0.0, volume * replayGainMultiplier * fadeMultiplier))
    }

    private func currentFrameOnQueue() -> AVAudioFramePosition {
        guard let nodeTime = playerNode.lastRenderTime,
              let playerTime = playerNode.playerTime(forNodeTime: nodeTime) else {
            return max(0, startFrameOffset)
        }
        return max(0, startFrameOffset + playerTime.sampleTime)
    }

    private func handleConfigurationChange() {
        queue.async { [weak self] in
            guard let self else { return }
            let wasPlaying = self.isPlaying
            let savedFrame = self.currentFrameOnQueue()
            self.scheduleToken &+= 1
            self.clearPreScheduledOnQueue()
            self.playerNode.stop()

            guard let file = self.currentFile else { return }

            let format = file.processingFormat
            self.engine.disconnectNodeOutput(self.playerNode)
            self.engine.connect(self.playerNode, to: self.engine.mainMixerNode, format: format)
            self.connectedFormat = format

            do {
                self.engine.prepare()
                try self.engine.start()
                self.fadeMultiplier = 1.0
                self.applyEffectiveVolumeOnQueue()
                self.startFrameOffset = min(savedFrame, file.length)
                if wasPlaying {
                    self.scheduleFromFrameOnQueue(self.startFrameOffset, file: file)
                    self.playerNode.play()
                }
            } catch {
                self.isPlaying = false
                self.onError?(error.localizedDescription)
            }
        }
    }
}
