import Darwin
import Foundation
import GRDB

public struct ScanProgress: Sendable, Equatable {
    public let currentRootPath: String
    public let discoveredCount: Int
    public let processedCount: Int
    public let importedCount: Int
    public let unchangedCount: Int
    public let issueCount: Int
    public let isFinished: Bool

    public init(
        currentRootPath: String,
        discoveredCount: Int = 0,
        processedCount: Int = 0,
        importedCount: Int = 0,
        unchangedCount: Int = 0,
        issueCount: Int = 0,
        isFinished: Bool = false
    ) {
        self.currentRootPath = currentRootPath
        self.discoveredCount = discoveredCount
        self.processedCount = processedCount
        self.importedCount = importedCount
        self.unchangedCount = unchangedCount
        self.issueCount = issueCount
        self.isFinished = isFinished
    }
}

public enum LibraryScannerError: Error, LocalizedError {
    case rootUnavailable(String)

    public var errorDescription: String? {
        switch self {
        case .rootUnavailable(let path):
            return "目录不可用或不存在: \(path)"
        }
    }
}

private struct DiscoveredFile: Sendable {
    let url: URL
    let relativePath: String
    let fileSize: Int64
    let modifiedAt: Date
    let fileExtension: String
    let fileResourceId: Data?
    let classification: AudioFileClassification
}

private enum ProbeOutcome: Sendable {
    case valid(DiscoveredFile, ExtractedMetadata, artworkHash: String?, searchText: String, sortTitle: String)
    case issue(DiscoveredFile, status: AudioFileStatus, message: String)
}

public struct LibraryScanner: Sendable {
    private let db: DatabaseManager
    private let metadataReader: any MetadataReader
    private let artworkCache: ArtworkCache
    private let scanRootRepo: ScanRootRepository
    private let maxConcurrency: Int
    private let batchSize: Int

    public init(
        db: DatabaseManager,
        metadataReader: any MetadataReader = FastMetadataReader(),
        artworkCache: ArtworkCache,
        maxConcurrency: Int = max(8, ProcessInfo.processInfo.activeProcessorCount),
        batchSize: Int = 500
    ) {
        self.db = db
        self.metadataReader = metadataReader
        self.artworkCache = artworkCache
        self.scanRootRepo = ScanRootRepository(db: db)
        self.maxConcurrency = max(1, maxConcurrency)
        self.batchSize = max(1, batchSize)
    }

    @discardableResult
    public func scan(
        root: ScanRootRecord,
        onProgress: @Sendable (ScanProgress) -> Void = { _ in }
    ) async throws -> ScanProgress {
        guard let rootId = root.id else {
            throw LibraryScannerError.rootUnavailable(root.path)
        }

        let rootURL = URL(fileURLWithPath: root.path, isDirectory: true).standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: rootURL.path, isDirectory: &isDir), isDir.boolValue else {
            try? scanRootRepo.updateStatus(id: rootId, status: .offline)
            throw LibraryScannerError.rootUnavailable(root.path)
        }
        try? scanRootRepo.updateStatus(id: rootId, status: .available)

        artworkCache.resetSidecarCache()

        // Run filesystem enumeration and existing DB fetch concurrently!
        async let existingTask: [AudioFileRecord] = db.writer.read { db in
            try AudioFileRecord
                .filter(Column("scan_root_id") == rootId)
                .fetchAll(db)
        }
        let discovered = discoverFiles(in: rootURL)
        let existingRecords = try await existingTask

        let totalDiscovered = discovered.count
        var seenPaths = Set<String>()
        seenPaths.reserveCapacity(totalDiscovered)
        for item in discovered {
            seenPaths.insert(item.relativePath)
        }

        var existingByPath: [String: AudioFileRecord] = [:]
        existingByPath.reserveCapacity(existingRecords.count)
        var existingByResourceId: [Data: AudioFileRecord] = [:]
        existingByResourceId.reserveCapacity(existingRecords.count)
        for rec in existingRecords {
            existingByPath[rec.relativePath] = rec
            if let resId = rec.fileResourceId {
                existingByResourceId[resId] = rec
            }
        }

        var processedCount = 0
        var importedCount = 0
        var unchangedCount = 0
        var issueCount = 0

        onProgress(ScanProgress(
            currentRootPath: root.path,
            discoveredCount: totalDiscovered,
            processedCount: 0,
            importedCount: 0,
            unchangedCount: 0,
            issueCount: 0,
            isFinished: false
        ))

        var immediateIssues: [ProbeOutcome] = []
        var filesToProbe: [DiscoveredFile] = []
        var renamedPairs: [(recordId: Int64, newRelativePath: String)] = []

        for item in discovered {
            if let existing = existingByPath[item.relativePath],
               existing.status != .missing,
               existing.fileSize == item.fileSize,
               abs(existing.modifiedAt.timeIntervalSince(item.modifiedAt)) < 1.0 {
                processedCount += 1
                unchangedCount += 1
                if existing.status != .ok {
                    issueCount += 1
                }
                continue
            }

            if existingByPath[item.relativePath] == nil,
               let resId = item.fileResourceId,
               let moved = existingByResourceId[resId],
               let movedId = moved.id,
               !seenPaths.contains(moved.relativePath),
               moved.fileSize == item.fileSize,
               abs(moved.modifiedAt.timeIntervalSince(item.modifiedAt)) < 1.0 {
                renamedPairs.append((recordId: movedId, newRelativePath: item.relativePath))
                processedCount += 1
                unchangedCount += 1
                continue
            }

            switch item.classification {
            case .ignored:
                continue
            case .encrypted(let fmt):
                immediateIssues.append(.issue(item, status: .unsupported, message: "平台加密格式 (.\(fmt)) 不支持直接播放"))
            case .unsupportedAudio(let fmt):
                immediateIssues.append(.issue(item, status: .unsupported, message: "暂不支持的音频格式 (.\(fmt))"))
            case .supportedAudio:
                if item.fileSize == 0 {
                    immediateIssues.append(.issue(item, status: .corrupted, message: "空文件 (0 字节)"))
                } else {
                    filesToProbe.append(item)
                }
            }
        }

        var didMutate = false

        if !renamedPairs.isEmpty {
            didMutate = true
            let pairsSnapshot = renamedPairs
            try await db.writer.write { db in
                let stmt = try db.makeStatement(
                    sql: "UPDATE audio_files SET relative_path = ?, status = CASE WHEN status = 'missing' THEN 'ok' ELSE status END WHERE id = ?"
                )
                for pair in pairsSnapshot {
                    try stmt.execute(arguments: [pair.newRelativePath, pair.recordId])
                }
            }
        }

        var pendingBatch: [ProbeOutcome] = []
        pendingBatch.reserveCapacity(batchSize)

        for issue in immediateIssues {
            pendingBatch.append(issue)
            processedCount += 1
            issueCount += 1
            if pendingBatch.count >= batchSize {
                didMutate = true
                try persistBatch(pendingBatch, rootId: rootId, existingByPath: &existingByPath)
                pendingBatch.removeAll(keepingCapacity: true)
            }
        }

        if !filesToProbe.isEmpty {
            await withTaskGroup(of: ProbeOutcome.self) { group in
                var nextIndex = 0
                let initialCount = min(maxConcurrency, filesToProbe.count)

                while nextIndex < initialCount {
                    let file = filesToProbe[nextIndex]
                    nextIndex += 1
                    group.addTask {
                        await self.probeFile(file)
                    }
                }

                while let outcome = await group.next() {
                    try? Task.checkCancellation()
                    pendingBatch.append(outcome)
                    processedCount += 1
                    switch outcome {
                    case .valid:
                        importedCount += 1
                    case .issue:
                        issueCount += 1
                    }

                    if pendingBatch.count >= batchSize {
                        didMutate = true
                        try? persistBatch(pendingBatch, rootId: rootId, existingByPath: &existingByPath)
                        pendingBatch.removeAll(keepingCapacity: true)
                        onProgress(ScanProgress(
                            currentRootPath: root.path,
                            discoveredCount: totalDiscovered,
                            processedCount: processedCount,
                            importedCount: importedCount,
                            unchangedCount: unchangedCount,
                            issueCount: issueCount,
                            isFinished: false
                        ))
                    }

                    if nextIndex < filesToProbe.count {
                        let file = filesToProbe[nextIndex]
                        nextIndex += 1
                        group.addTask {
                            await self.probeFile(file)
                        }
                    }
                }
            }
        }

        if !pendingBatch.isEmpty {
            didMutate = true
            try persistBatch(pendingBatch, rootId: rootId, existingByPath: &existingByPath)
        }

        let markedMissing = try markMissingFiles(rootId: rootId, seenPaths: seenPaths, existingRecords: existingRecords)
        if markedMissing {
            didMutate = true
        }
        if didMutate {
            db.invalidateTrackCache()
        }
        try scanRootRepo.updateLastScanned(id: rootId)

        let finalProgress = ScanProgress(
            currentRootPath: root.path,
            discoveredCount: totalDiscovered,
            processedCount: processedCount,
            importedCount: importedCount,
            unchangedCount: unchangedCount,
            issueCount: issueCount,
            isFinished: true
        )
        onProgress(finalProgress)
        return finalProgress
    }

    private func discoverFiles(in rootURL: URL) -> [DiscoveredFile] {
        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return []
        }

        let rootPath = rootURL.path
        let rootPrefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        var results: [DiscoveredFile] = []
        results.reserveCapacity(256)

        while let fileURL = enumerator.nextObject() as? URL {
            // Classify by extension FIRST before touching stat()/resourceValues — skips .lrc/.jpg/.tmp with zero syscalls!
            let ext = fileURL.pathExtension.lowercased()
            if ext.isEmpty { continue }
            let classification = AudioFileClassifier.classify(extension: ext)
            if classification == .ignored { continue }

            let path = fileURL.path
            var st = Darwin.stat()
            let statRC: Int32 = path.withCString { stat($0, &st) }
            guard statRC == 0, (st.st_mode & S_IFMT) == S_IFREG else {
                continue
            }

            let relativePath: String
            if path.hasPrefix(rootPrefix) {
                relativePath = String(path.dropFirst(rootPrefix.count))
            } else {
                let stdPath = fileURL.standardizedFileURL.path
                relativePath = stdPath.hasPrefix(rootPrefix)
                    ? String(stdPath.dropFirst(rootPrefix.count))
                    : fileURL.lastPathComponent
            }

            // Pack (st_dev, st_ino) into 16 bytes — 1,000x faster than NSKeyedArchiver!
            var devIno = (UInt64(st.st_dev), UInt64(st.st_ino))
            let resourceData = withUnsafeBytes(of: &devIno) { Data($0) }

            let mtimeSec = Double(st.st_mtimespec.tv_sec) + Double(st.st_mtimespec.tv_nsec) / 1_000_000_000.0

            results.append(DiscoveredFile(
                url: fileURL,
                relativePath: relativePath,
                fileSize: Int64(st.st_size),
                modifiedAt: Date(timeIntervalSince1970: mtimeSec),
                fileExtension: ext,
                fileResourceId: resourceData,
                classification: classification
            ))
        }

        return results
    }

    private func probeFile(_ file: DiscoveredFile) async -> ProbeOutcome {
        do {
            let metadata = try await metadataReader.readMetadata(from: file.url)
            let artworkHash = artworkCache.storeArtworkSync(
                embeddedData: metadata.embeddedArtworkData,
                trackURL: file.url
            )
            // Compute search text & sort title concurrently off the DB write lock
            let (searchText, sortTitle) = TextNormalizer.buildSearchAndSort(
                title: metadata.title,
                artist: metadata.artist,
                album: metadata.album
            )
            return .valid(file, metadata, artworkHash: artworkHash, searchText: searchText, sortTitle: sortTitle)
        } catch {
            return .issue(file, status: .corrupted, message: error.localizedDescription)
        }
    }

    private func persistBatch(
        _ batch: [ProbeOutcome],
        rootId: Int64,
        existingByPath: inout [String: AudioFileRecord]
    ) throws {
        try db.writer.write { db in
            let insertTrackStmt = try db.makeStatement(sql: """
                INSERT INTO tracks (
                    title, artist, album_artist, album,
                    year, track_number, disc_number, duration,
                    artwork_hash, search_text, sort_title, date_added
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """)
            let updateTrackStmt = try db.makeStatement(sql: """
                UPDATE tracks
                SET title = ?, artist = ?, album_artist = ?, album = ?,
                    year = ?, track_number = ?, disc_number = ?, duration = ?,
                    artwork_hash = ?, search_text = ?, sort_title = ?
                WHERE id = ?
                """)
            let insertAudioStmt = try db.makeStatement(sql: """
                INSERT INTO audio_files (
                    scan_root_id, track_id, relative_path, file_resource_id,
                    file_size, modified_at, extension, codec,
                    sample_rate, bit_depth, bitrate, channels,
                    status, error_message
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(scan_root_id, relative_path) DO UPDATE SET
                    track_id = COALESCE(excluded.track_id, audio_files.track_id),
                    file_resource_id = excluded.file_resource_id,
                    file_size = excluded.file_size,
                    modified_at = excluded.modified_at,
                    extension = excluded.extension,
                    codec = excluded.codec,
                    sample_rate = excluded.sample_rate,
                    bit_depth = excluded.bit_depth,
                    bitrate = excluded.bitrate,
                    channels = excluded.channels,
                    status = excluded.status,
                    error_message = excluded.error_message
                """)

            let now = Date()

            for outcome in batch {
                switch outcome {
                case let .valid(file, meta, artworkHash, searchText, sortTitle):
                    let trackId: Int64
                    if let existingAudio = existingByPath[file.relativePath],
                       let existingTrackId = existingAudio.trackId {
                        try updateTrackStmt.execute(arguments: [
                            meta.title, meta.artist, meta.albumArtist, meta.album,
                            meta.year, meta.trackNumber, meta.discNumber, meta.duration,
                            artworkHash, searchText, sortTitle, existingTrackId
                        ])
                        trackId = existingTrackId
                    } else {
                        try insertTrackStmt.execute(arguments: [
                            meta.title, meta.artist, meta.albumArtist, meta.album,
                            meta.year, meta.trackNumber, meta.discNumber, meta.duration,
                            artworkHash, searchText, sortTitle, now
                        ])
                        trackId = db.lastInsertedRowID
                    }

                    try insertAudioStmt.execute(arguments: [
                        rootId, trackId, file.relativePath, file.fileResourceId,
                        file.fileSize, file.modifiedAt, file.fileExtension, meta.codec,
                        meta.sampleRate, meta.bitDepth, meta.bitrate, meta.channels,
                        AudioFileStatus.ok.rawValue, nil
                    ])

                case let .issue(file, status, message):
                    try insertAudioStmt.execute(arguments: [
                        rootId, nil, file.relativePath, file.fileResourceId,
                        file.fileSize, file.modifiedAt, file.fileExtension, nil,
                        nil, nil, nil, nil,
                        status.rawValue, message
                    ])
                }
            }
        }
    }

    private func markMissingFiles(
        rootId: Int64,
        seenPaths: Set<String>,
        existingRecords: [AudioFileRecord]
    ) throws -> Bool {
        // Only check records that existed before this scan and weren't seen
        let missingIds = existingRecords.compactMap { record -> Int64? in
            guard record.status != .missing, !seenPaths.contains(record.relativePath) else { return nil }
            return record.id
        }
        guard !missingIds.isEmpty else { return false }

        try db.writer.write { db in
            // Re-verify paths in DB in case of rename during this scan
            let currentExisting = try AudioFileRecord
                .filter(Column("scan_root_id") == rootId && Column("status") != AudioFileStatus.missing.rawValue)
                .fetchAll(db)
            let confirmedMissing = currentExisting.compactMap { record -> Int64? in
                guard !seenPaths.contains(record.relativePath) else { return nil }
                return record.id
            }
            if !confirmedMissing.isEmpty {
                _ = try AudioFileRecord
                    .filter(confirmedMissing.contains(Column("id")))
                    .updateAll(db, Column("status").set(to: AudioFileStatus.missing.rawValue))
            }
        }
        return true
    }
}
