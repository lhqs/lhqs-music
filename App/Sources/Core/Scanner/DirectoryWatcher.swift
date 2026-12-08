import CoreServices
import Foundation

public final class DirectoryWatcher: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.lhqs.music.fs-watcher")
    private let debounceInterval: TimeInterval
    private let onChange: @Sendable ([String]) -> Void

    private var stream: FSEventStreamRef?
    private var watchedPaths: [String] = []
    private var pendingPaths: Set<String> = []
    private var debounceWorkItem: DispatchWorkItem?

    public init(
        debounceInterval: TimeInterval = 0.8,
        onChange: @escaping @Sendable ([String]) -> Void
    ) {
        self.debounceInterval = debounceInterval
        self.onChange = onChange
    }

    deinit {
        stopSync()
    }

    public func updateWatchedPaths(_ paths: [String]) {
        let uniquePaths = Array(Set(paths)).filter { FileManager.default.fileExists(atPath: $0) }.sorted()
        queue.async { [weak self] in
            guard let self else { return }
            guard uniquePaths != self.watchedPaths else { return }
            self.stopOnQueue()
            self.watchedPaths = uniquePaths
            self.startOnQueue()
        }
    }

    public func stop() {
        queue.async { [weak self] in
            self?.stopOnQueue()
        }
    }

    private func stopSync() {
        queue.sync {
            stopOnQueue()
        }
    }

    private func startOnQueue() {
        guard !watchedPaths.isEmpty else { return }

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, clientCallBackInfo, numEvents, eventPaths, _, _ in
            guard let info = clientCallBackInfo else { return }
            let watcher = Unmanaged<DirectoryWatcher>.fromOpaque(info).takeUnretainedValue()
            guard let pathsPtr = unsafeBitCast(eventPaths, to: UnsafePointer<UnsafePointer<CChar>>?.self) else {
                return
            }
            var paths: [String] = []
            paths.reserveCapacity(numEvents)
            for i in 0..<numEvents {
                paths.append(String(cString: pathsPtr[i]))
            }
            watcher.handleEventsOnQueue(paths)
        }

        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes == 0 ? 0 : 0 // Using C-array mode
        )

        guard let newStream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            watchedPaths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.4,
            flags | FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents)
        ) else {
            return
        }

        FSEventStreamSetDispatchQueue(newStream, queue)
        FSEventStreamStart(newStream)
        self.stream = newStream
    }

    private func stopOnQueue() {
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        pendingPaths.removeAll()

        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
    }

    private func handleEventsOnQueue(_ paths: [String]) {
        for p in paths {
            pendingPaths.insert(p)
        }

        debounceWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let changed = Array(self.pendingPaths)
            self.pendingPaths.removeAll()
            guard !changed.isEmpty else { return }
            self.onChange(changed)
        }
        debounceWorkItem = workItem
        queue.asyncAfter(deadline: .now() + debounceInterval, execute: workItem)
    }
}
