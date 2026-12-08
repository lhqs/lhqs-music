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
    case valid(DiscoveredFile, ExtractedMetadata, artworkHash: String?)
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
        metadataReader: any MetadataReader = AVFoundationMetadataReader(),
        artworkCache: ArtworkCache,
        maxConcurrency: Int = 6,
        batchSize: Int = 150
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

        let discovered = discoverFiles(in: rootURL)
        let totalDiscovered = discovered.count
        let seenPaths = Set(discovered.map(\.relativePath))

        let existingRecords = try await db.writer.read { db in
            try AudioFileRecord
                .filter(Column("scan_root_id") == rootId)
                .fetchAll(db)
        }
        var existingByPath: [String: AudioFileRecord] = [:]
        var existingByResourceId: [Data: AudioFileRecord] = [:]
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

        if !renamedPairs.isEmpty {
            let pairsSnapshot = renamedPairs
            try await db.writer.write { db in
                for pair in pairsSnapshot {
                    try db.execute(
                        sql: "UPDATE audio_files SET relative_path = ?, status = CASE WHEN status = 'missing' THEN 'ok' ELSE status END WHERE id = ?",
                        arguments: [pair.newRelativePath, pair.recordId]
                    )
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
                try persistBatch(pendingBatch, rootId: rootId)
                pendingBatch.removeAll(keepingCapacity: true)
            }
        }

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
                    try? persistBatch(pendingBatch, rootId: rootId)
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

        if !pendingBatch.isEmpty {
            try persistBatch(pendingBatch, rootId: rootId)
        }

        try markMissingFiles(rootId: rootId, seenPaths: seenPaths)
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
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .fileSizeKey,
            .contentModificationDateKey,
            .fileResourceIdentifierKey
        ]

        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return []
        }

        let rootPrefix = rootURL.path.hasSuffix("/") ? rootURL.path : rootURL.path + "/"
        var results: [DiscoveredFile] = []

        while let fileURL = enumerator.nextObject() as? URL {
            guard let values = try? fileURL.resourceValues(forKeys: keys),
                  values.isRegularFile == true else {
                continue
            }

            let classification = AudioFileClassifier.classify(url: fileURL)
            if classification == .ignored { continue }

            let stdPath = fileURL.standardizedFileURL.path
            let relativePath = stdPath.hasPrefix(rootPrefix)
                ? String(stdPath.dropFirst(rootPrefix.count))
                : fileURL.lastPathComponent

            var resourceData: Data?
            if let resourceId = values.fileResourceIdentifier {
                resourceData = try? NSKeyedArchiver.archivedData(
                    withRootObject: resourceId,
                    requiringSecureCoding: true
                )
            }

            results.append(DiscoveredFile(
                url: fileURL,
                relativePath: relativePath,
                fileSize: Int64(values.fileSize ?? 0),
                modifiedAt: values.contentModificationDate ?? Date(),
                fileExtension: fileURL.pathExtension.lowercased(),
                fileResourceId: resourceData,
                classification: classification
            ))
        }

        return results
    }

    private func probeFile(_ file: DiscoveredFile) async -> ProbeOutcome {
        do {
            let metadata = try await metadataReader.readMetadata(from: file.url)
            let artworkHash = await artworkCache.storeArtwork(
                embeddedData: metadata.embeddedArtworkData,
                trackURL: file.url
            )
            return .valid(file, metadata, artworkHash: artworkHash)
        } catch {
            return .issue(file, status: .corrupted, message: error.localizedDescription)
        }
    }

    private func persistBatch(_ batch: [ProbeOutcome], rootId: Int64) throws {
        try db.writer.write { db in
            for outcome in batch {
                switch outcome {
                case let .valid(file, meta, artworkHash):
                    let searchText = TextNormalizer.buildSearchText(
                        title: meta.title,
                        artist: meta.artist,
                        album: meta.album
                    )
                    let sortTitle = TextNormalizer.buildSortTitle(meta.title)

                    if var existingAudio = try AudioFileRecord
                        .filter(Column("scan_root_id") == rootId && Column("relative_path") == file.relativePath)
                        .fetchOne(db) {
                        var trackId = existingAudio.trackId
                        if let existingTrackId = trackId,
                           var existingTrack = try TrackRecord.fetchOne(db, key: existingTrackId) {
                            existingTrack.title = meta.title
                            existingTrack.artist = meta.artist
                            existingTrack.albumArtist = meta.albumArtist
                            existingTrack.album = meta.album
                            existingTrack.year = meta.year
                            existingTrack.trackNumber = meta.trackNumber
                            existingTrack.discNumber = meta.discNumber
                            existingTrack.duration = meta.duration
                            existingTrack.artworkHash = artworkHash
                            existingTrack.searchText = searchText
                            existingTrack.sortTitle = sortTitle
                            try existingTrack.update(db)
                        } else {
                            var newTrack = TrackRecord(
                                title: meta.title,
                                artist: meta.artist,
                                albumArtist: meta.albumArtist,
                                album: meta.album,
                                year: meta.year,
                                trackNumber: meta.trackNumber,
                                discNumber: meta.discNumber,
                                duration: meta.duration,
                                artworkHash: artworkHash,
                                searchText: searchText,
                                sortTitle: sortTitle
                            )
                            try newTrack.insert(db)
                            trackId = newTrack.id
                        }

                        existingAudio.trackId = trackId
                        existingAudio.fileResourceId = file.fileResourceId
                        existingAudio.fileSize = file.fileSize
                        existingAudio.modifiedAt = file.modifiedAt
                        existingAudio.fileExtension = file.fileExtension
                        existingAudio.codec = meta.codec
                        existingAudio.sampleRate = meta.sampleRate
                        existingAudio.bitDepth = meta.bitDepth
                        existingAudio.bitrate = meta.bitrate
                        existingAudio.channels = meta.channels
                        existingAudio.status = .ok
                        existingAudio.errorMessage = nil
                        try existingAudio.update(db)
                    } else {
                        var newTrack = TrackRecord(
                            title: meta.title,
                            artist: meta.artist,
                            albumArtist: meta.albumArtist,
                            album: meta.album,
                            year: meta.year,
                            trackNumber: meta.trackNumber,
                            discNumber: meta.discNumber,
                            duration: meta.duration,
                            artworkHash: artworkHash,
                            searchText: searchText,
                            sortTitle: sortTitle
                        )
                        try newTrack.insert(db)

                        var newAudio = AudioFileRecord(
                            scanRootId: rootId,
                            trackId: newTrack.id,
                            relativePath: file.relativePath,
                            fileResourceId: file.fileResourceId,
                            fileSize: file.fileSize,
                            modifiedAt: file.modifiedAt,
                            fileExtension: file.fileExtension,
                            codec: meta.codec,
                            sampleRate: meta.sampleRate,
                            bitDepth: meta.bitDepth,
                            bitrate: meta.bitrate,
                            channels: meta.channels,
                            status: .ok,
                            errorMessage: nil
                        )
                        try newAudio.insert(db)
                    }

                case let .issue(file, status, message):
                    if var existingAudio = try AudioFileRecord
                        .filter(Column("scan_root_id") == rootId && Column("relative_path") == file.relativePath)
                        .fetchOne(db) {
                        existingAudio.fileResourceId = file.fileResourceId
                        existingAudio.fileSize = file.fileSize
                        existingAudio.modifiedAt = file.modifiedAt
                        existingAudio.fileExtension = file.fileExtension
                        existingAudio.status = status
                        existingAudio.errorMessage = message
                        try existingAudio.update(db)
                    } else {
                        var newAudio = AudioFileRecord(
                            scanRootId: rootId,
                            trackId: nil,
                            relativePath: file.relativePath,
                            fileResourceId: file.fileResourceId,
                            fileSize: file.fileSize,
                            modifiedAt: file.modifiedAt,
                            fileExtension: file.fileExtension,
                            status: status,
                            errorMessage: message
                        )
                        try newAudio.insert(db)
                    }
                }
            }
        }
    }

    private func markMissingFiles(rootId: Int64, seenPaths: Set<String>) throws {
        try db.writer.write { db in
            let existing = try AudioFileRecord
                .filter(Column("scan_root_id") == rootId && Column("status") != AudioFileStatus.missing.rawValue)
                .fetchAll(db)
            let missingIds = existing.compactMap { record -> Int64? in
                guard !seenPaths.contains(record.relativePath) else { return nil }
                return record.id
            }
            if !missingIds.isEmpty {
                _ = try AudioFileRecord
                    .filter(missingIds.contains(Column("id")))
                    .updateAll(db, Column("status").set(to: AudioFileStatus.missing.rawValue))
            }
        }
    }
}
