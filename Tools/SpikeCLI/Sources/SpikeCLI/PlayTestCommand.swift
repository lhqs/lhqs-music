import AVFoundation
import Foundation

final class SpikeAudioEngine: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.lhqs.spike.audio-engine")
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()

    private var configObserver: NSObjectProtocol?
    private var playlist: [URL] = []
    private var currentIndex: Int = 0
    private var currentFile: AVAudioFile?
    private var connectedFormat: AVAudioFormat?

    private var scheduleToken: UInt64 = 0
    private var startFrameOffset: AVAudioFramePosition = 0
    private var isPlaying = false

    private let minRemainingFrames: AVAudioFrameCount = 512

    init(files: [URL]) {
        self.playlist = files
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

    func playTrack(at index: Int) {
        queue.async { [weak self] in
            self?.loadAndPlayOnQueue(index: index, startFrame: 0)
        }
    }

    func nextTrack() {
        queue.async { [weak self] in
            guard let self, !self.playlist.isEmpty else { return }
            let next = (self.currentIndex + 1) % self.playlist.count
            self.loadAndPlayOnQueue(index: next, startFrame: 0)
        }
    }

    func previousTrack() {
        queue.async { [weak self] in
            guard let self, !self.playlist.isEmpty else { return }
            let prev = (self.currentIndex - 1 + self.playlist.count) % self.playlist.count
            self.loadAndPlayOnQueue(index: prev, startFrame: 0)
        }
    }

    func togglePause() {
        queue.async { [weak self] in
            guard let self, let file = self.currentFile else { return }
            if self.isPlaying {
                self.startFrameOffset = self.currentFrameOnQueue()
                self.scheduleToken &+= 1
                self.playerNode.stop()
                self.isPlaying = false
                let sec = Double(self.startFrameOffset) / file.processingFormat.sampleRate
                print("[Paused] at \(String(format: "%.2fs", sec))")
            } else {
                self.scheduleFromFrameOnQueue(self.startFrameOffset, file: file)
                self.playerNode.play()
                self.isPlaying = true
                let sec = Double(self.startFrameOffset) / file.processingFormat.sampleRate
                print("[Resumed] from \(String(format: "%.2fs", sec))")
            }
        }
    }

    func seek(toSeconds seconds: Double) {
        queue.async { [weak self] in
            guard let self, let file = self.currentFile else { return }
            let sampleRate = file.processingFormat.sampleRate
            let targetFrame = AVAudioFramePosition(max(0, seconds) * sampleRate)
            self.seekOnQueue(toFrame: targetFrame, file: file)
        }
    }

    func seekNearEnd(offsetFromEndSeconds: Double) {
        queue.async { [weak self] in
            guard let self, let file = self.currentFile else { return }
            let sampleRate = file.processingFormat.sampleRate
            let duration = Double(file.length) / sampleRate
            let targetSeconds = max(0, duration - offsetFromEndSeconds)
            let targetFrame = AVAudioFramePosition(targetSeconds * sampleRate)
            print("[SeekNearEnd] duration=\(String(format: "%.3fs", duration)), target=\(String(format: "%.3fs", targetSeconds))")
            self.seekOnQueue(toFrame: targetFrame, file: file)
        }
    }

    func status() {
        queue.async { [weak self] in
            guard let self, let file = self.currentFile else {
                print("[Status] No track loaded.")
                return
            }
            let sr = file.processingFormat.sampleRate
            let ch = file.processingFormat.channelCount
            let cur = Double(self.currentFrameOnQueue()) / sr
            let total = Double(file.length) / sr
            let name = self.playlist[self.currentIndex].lastPathComponent
            print("[Status] Track \(self.currentIndex + 1)/\(self.playlist.count): \(name)")
            print("         State=\(self.isPlaying ? "Playing" : "Paused") | \(String(format: "%.2f", cur))s / \(String(format: "%.2f", total))s | \(Int(sr))Hz \(ch)ch | EngineRunning=\(self.engine.isRunning)")
        }
    }

    func runAutomatedBoundarySuite() async {
        print("\n=== Starting Automated Boundary & Multi-Format Suite ===")
        for idx in playlist.indices {
            playTrack(at: idx)
            try? await Task.sleep(for: .milliseconds(500))

            let duration = await getCurrentDuration()
            if duration > 2.0 {
                print("  -> Seeking to 50% (\(String(format: "%.2fs", duration * 0.5)))")
                seek(toSeconds: duration * 0.5)
                try? await Task.sleep(for: .milliseconds(400))

                print("  -> Seeking to duration - 1.0s")
                seekNearEnd(offsetFromEndSeconds: 1.0)
                try? await Task.sleep(for: .milliseconds(400))

                print("  -> Seeking to duration - 0.05s (near-end)")
                seekNearEnd(offsetFromEndSeconds: 0.05)
                try? await Task.sleep(for: .milliseconds(400))

                print("  -> Seeking to duration - 0.001s (boundary guard)")
                seekNearEnd(offsetFromEndSeconds: 0.001)
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
        print("=== Automated Suite Complete ===\n")
    }

    private func getCurrentDuration() async -> Double {
        await withCheckedContinuation { cont in
            queue.async { [weak self] in
                guard let file = self?.currentFile else {
                    cont.resume(returning: 0)
                    return
                }
                cont.resume(returning: Double(file.length) / file.processingFormat.sampleRate)
            }
        }
    }

    private func loadAndPlayOnQueue(index: Int, startFrame: AVAudioFramePosition) {
        guard index >= 0, index < playlist.count else { return }
        let url = playlist[index]

        scheduleToken &+= 1
        playerNode.stop()

        do {
            let file = try AVAudioFile(forReading: url)
            let format = file.processingFormat

            if connectedFormat != format {
                let wasRunning = engine.isRunning
                if wasRunning {
                    engine.pause()
                }
                engine.disconnectNodeOutput(playerNode)
                engine.connect(playerNode, to: engine.mainMixerNode, format: format)
                connectedFormat = format
                print("[Engine] Connected playerNode with format: \(Int(format.sampleRate))Hz, \(format.channelCount)ch")
            }

            if !engine.isRunning {
                engine.prepare()
                try engine.start()
                print("[Engine] Started AVAudioEngine.")
            }

            currentIndex = index
            currentFile = file
            startFrameOffset = startFrame
            isPlaying = true

            let duration = Double(file.length) / format.sampleRate
            print("[Play] [\(index + 1)/\(playlist.count)] \(url.lastPathComponent) | \(Int(format.sampleRate))Hz \(format.channelCount)ch | \(String(format: "%.2fs", duration)) | frames=\(file.length)")

            scheduleFromFrameOnQueue(startFrame, file: file)
            playerNode.play()
        } catch {
            isPlaying = false
            print("[Error] Failed to load/play \(url.lastPathComponent): \(error)")
        }
    }

    private func seekOnQueue(toFrame targetFrame: AVAudioFramePosition, file: AVAudioFile) {
        let clamped = max(0, min(targetFrame, file.length))
        scheduleToken &+= 1
        playerNode.stop()

        startFrameOffset = clamped
        scheduleFromFrameOnQueue(clamped, file: file)
        if isPlaying {
            if !engine.isRunning {
                try? engine.start()
            }
            playerNode.play()
        }
    }

    private func scheduleFromFrameOnQueue(_ startFrame: AVAudioFramePosition, file: AVAudioFile) {
        let remaining = file.length - startFrame
        guard remaining > AVAudioFramePosition(minRemainingFrames) else {
            print("[BoundaryGuard] Remaining frames (\(remaining)) <= \(minRemainingFrames); triggering natural track completion.")
            let expectedIndex = currentIndex
            queue.async { [weak self] in
                guard let self, self.currentIndex == expectedIndex, self.isPlaying else { return }
                let next = (self.currentIndex + 1) % self.playlist.count
                self.loadAndPlayOnQueue(index: next, startFrame: 0)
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
                print("[TrackCompleted] Advancing to next track...")
                let next = (self.currentIndex + 1) % self.playlist.count
                self.loadAndPlayOnQueue(index: next, startFrame: 0)
            }
        }
    }

    private func currentFrameOnQueue() -> AVAudioFramePosition {
        guard let nodeTime = playerNode.lastRenderTime,
              let playerTime = playerNode.playerTime(forNodeTime: nodeTime) else {
            return startFrameOffset
        }
        return max(0, startFrameOffset + playerTime.sampleTime)
    }

    private func handleConfigurationChange() {
        queue.async { [weak self] in
            guard let self else { return }
            print("\n[ConfigChange] AVAudioEngineConfigurationChange detected! (Output device changed / sleep-wake)")

            let wasPlaying = self.isPlaying
            let savedFrame = self.currentFrameOnQueue()
            self.scheduleToken &+= 1
            self.playerNode.stop()

            guard let file = self.currentFile else {
                print("[ConfigChange] No active file; engine ready.")
                return
            }

            let format = file.processingFormat
            self.engine.disconnectNodeOutput(self.playerNode)
            self.engine.connect(self.playerNode, to: self.engine.mainMixerNode, format: format)
            self.connectedFormat = format

            do {
                self.engine.prepare()
                try self.engine.start()
                self.startFrameOffset = min(savedFrame, file.length)
                if wasPlaying {
                    self.scheduleFromFrameOnQueue(self.startFrameOffset, file: file)
                    self.playerNode.play()
                    let sec = Double(self.startFrameOffset) / format.sampleRate
                    print("[ConfigChange] Recovered playback at \(String(format: "%.2fs", sec))!\n")
                } else {
                    print("[ConfigChange] Engine restarted in paused state.\n")
                }
            } catch {
                self.isPlaying = false
                print("[ConfigChange] Recovery failed: \(error)\n")
            }
        }
    }
}

enum PlayTestCommand {
    static func run(args: [String]) async {
        var filePaths: [String] = []
        var autoMode = false

        for arg in args {
            switch arg {
            case "--auto":
                autoMode = true
            case "-h", "--help":
                print("Usage: spike-cli play-test <file1> [file2 ...] [--auto]")
                return
            default:
                if arg.hasPrefix("-") {
                    fputs("Unknown option: \(arg)\n", stderr)
                    exit(1)
                }
                filePaths.append(NSString(string: arg).expandingTildeInPath)
            }
        }

        guard !filePaths.isEmpty else {
            fputs("Error: provide at least one audio file.\n", stderr)
            exit(1)
        }

        var urls: [URL] = []
        for path in filePaths {
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: url.path) else {
                fputs("Error: file not found: \(url.path)\n", stderr)
                exit(1)
            }
            urls.append(url)
        }

        let player = SpikeAudioEngine(files: urls)

        if autoMode {
            await player.runAutomatedBoundarySuite()
            return
        }

        print("============================================================")
        print("SPIKE PHASE 0 - AUDIO ENGINE INTERACTIVE TEST")
        print("============================================================")
        print("Loaded \(urls.count) file(s). Commands:")
        print("  n         : Next track (test multi-sample-rate/format switch)")
        print("  p         : Previous track")
        print("  space/pp  : Pause / Resume")
        print("  s <sec>   : Seek to <sec> seconds")
        print("  e         : Seek to (duration - 0.05s) near-end boundary")
        print("  b         : Run automated boundary & rapid-switch suite")
        print("  i         : Print current status")
        print("  q         : Quit")
        print("")
        print("Tip: Switch output device in macOS Sound Settings or plug/unplug")
        print("     headphones while playing to test AVAudioEngineConfigurationChange.")
        print("============================================================\n")

        player.playTrack(at: 0)

        while let line = readLine(strippingNewline: true) {
            let cmd = line.trimmingCharacters(in: .whitespaces)
            if cmd == "q" || cmd == "quit" {
                break
            } else if cmd == "n" {
                player.nextTrack()
            } else if cmd == "p" {
                player.previousTrack()
            } else if cmd == "pp" || cmd == "pause" || cmd.isEmpty {
                player.togglePause()
            } else if cmd == "e" {
                player.seekNearEnd(offsetFromEndSeconds: 0.05)
            } else if cmd == "b" {
                await player.runAutomatedBoundarySuite()
            } else if cmd == "i" {
                player.status()
            } else if cmd.hasPrefix("s ") {
                let secStr = String(cmd.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if let sec = Double(secStr) {
                    player.seek(toSeconds: sec)
                } else {
                    print("Invalid seconds: \(secStr)")
                }
            } else {
                print("Unknown command: '\(cmd)' (use n, p, pp, s <sec>, e, b, i, q)")
            }
        }
    }
}
