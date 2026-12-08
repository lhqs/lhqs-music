import AVFoundation
import Foundation

enum FileCategory: String, Sendable {
    case supportedAudio = "Supported Audio"
    case otherAudio = "Other Audio"
    case encrypted = "Encrypted (Platform DRM)"
    case nonAudio = "Non-Audio / Sidecar"
}

struct MojibakeSample: Sendable {
    let path: String
    let field: String
    let value: String
    let reason: String
}

struct TrackProbeResult: Sendable {
    let path: String
    let ext: String
    let loadSucceeded: Bool
    let errorMessage: String?
    let duration: Double
    let title: String?
    let artist: String?
    let albumArtist: String?
    let album: String?
    let hasArtwork: Bool
    let artworkFromCommon: Bool
    let sampleRate: Int?
    let channels: Int?
    let mojibakeSamples: [MojibakeSample]
}

struct FormatAggregate: Sendable {
    var count = 0
    var loadFailed = 0
    var durationInvalid = 0
    var missingTitle = 0
    var missingArtist = 0
    var missingAlbumArtist = 0
    var missingAlbum = 0
    var artworkFound = 0
    var artworkFromCommon = 0
}

enum ScanCommand {
    static let supportedAudioExts: Set<String> = [
        "mp3", "flac", "m4a", "aac", "wav", "aiff", "aif", "alac", "caf"
    ]

    static let otherAudioExts: Set<String> = [
        "ogg", "opus", "ape", "wv", "wma", "dsf", "dff", "cue", "mpc", "m4b"
    ]

    static let encryptedExts: Set<String> = [
        "ncm", "qmc0", "qmc3", "qmcflac", "qmcogg", "mflac", "mgg",
        "mmp4", "kgm", "kgma", "vpr", "tm0", "tm2", "tm3", "tm6", "kwm"
    ]

    static func run(args: [String]) async {
        var directoryPath: String?
        var limit: Int?
        var concurrency = 8

        var i = 0
        while i < args.count {
            let arg = args[i]
            switch arg {
            case "--limit":
                i += 1
                if i < args.count, let val = Int(args[i]), val > 0 {
                    limit = val
                } else {
                    fputs("Invalid --limit value\n", stderr)
                    exit(1)
                }
            case "--concurrency":
                i += 1
                if i < args.count, let val = Int(args[i]), val > 0 {
                    concurrency = min(val, 32)
                } else {
                    fputs("Invalid --concurrency value\n", stderr)
                    exit(1)
                }
            case "-h", "--help":
                print("Usage: spike-cli scan <directory> [--limit <n>] [--concurrency <n>]")
                return
            default:
                if arg.hasPrefix("-") {
                    fputs("Unknown option: \(arg)\n", stderr)
                    exit(1)
                }
                directoryPath = arg
            }
            i += 1
        }

        guard let rawPath = directoryPath else {
            fputs("Error: missing <directory> argument.\n", stderr)
            exit(1)
        }

        let expandedPath = NSString(string: rawPath).expandingTildeInPath
        let rootURL = URL(fileURLWithPath: expandedPath, isDirectory: true)

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: rootURL.path, isDirectory: &isDir), isDir.boolValue else {
            fputs("Error: directory does not exist: \(rootURL.path)\n", stderr)
            exit(1)
        }

        print("Scanning directory: \(rootURL.path)")
        let walkStart = ContinuousClock.now

        var extCounts: [String: Int] = [:]
        var categoryCounts: [FileCategory: Int] = [:]
        var supportedFiles: [(url: URL, ext: String)] = []
        var totalFiles = 0
        var zeroByteFiles = 0

        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        if let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) {
            while let fileURL = enumerator.nextObject() as? URL {
                guard let values = try? fileURL.resourceValues(forKeys: keys),
                      values.isRegularFile == true else {
                    continue
                }

                totalFiles += 1
                if (values.fileSize ?? 0) == 0 {
                    zeroByteFiles += 1
                }

                let ext = fileURL.pathExtension.lowercased()
                let displayExt = ext.isEmpty ? "<no-ext>" : ".\(ext)"
                extCounts[displayExt, default: 0] += 1

                let category = classify(ext: ext)
                categoryCounts[category, default: 0] += 1

                if category == .supportedAudio {
                    supportedFiles.append((fileURL, ext))
                }
            }
        }

        let walkDuration = ContinuousClock.now - walkStart

        let filesToProbe: [(url: URL, ext: String)]
        if let limit, limit < supportedFiles.count {
            filesToProbe = Array(supportedFiles.prefix(limit))
        } else {
            filesToProbe = supportedFiles
        }

        print("Discovered \(totalFiles) files (\(supportedFiles.count) supported audio) in \(formatDuration(walkDuration)).")
        print("Probing \(filesToProbe.count) audio files with AVURLAsset (concurrency=\(concurrency))...\n")

        let probeStart = ContinuousClock.now
        var results: [TrackProbeResult] = []
        results.reserveCapacity(filesToProbe.count)

        await withTaskGroup(of: TrackProbeResult.self) { group in
            var nextIndex = 0
            let initialBatch = min(concurrency, filesToProbe.count)
            while nextIndex < initialBatch {
                let item = filesToProbe[nextIndex]
                nextIndex += 1
                group.addTask {
                    await probeAsset(url: item.url, ext: item.ext)
                }
            }

            while let result = await group.next() {
                results.append(result)
                if results.count % 500 == 0 {
                    print("  Probed \(results.count)/\(filesToProbe.count)...")
                }
                if nextIndex < filesToProbe.count {
                    let item = filesToProbe[nextIndex]
                    nextIndex += 1
                    group.addTask {
                        await probeAsset(url: item.url, ext: item.ext)
                    }
                }
            }
        }

        let probeDuration = ContinuousClock.now - probeStart

        printReport(
            rootPath: rootURL.path,
            totalFiles: totalFiles,
            zeroByteFiles: zeroByteFiles,
            walkDuration: walkDuration,
            probeDuration: probeDuration,
            categoryCounts: categoryCounts,
            extCounts: extCounts,
            results: results
        )
    }

    static func classify(ext: String) -> FileCategory {
        if supportedAudioExts.contains(ext) { return .supportedAudio }
        if encryptedExts.contains(ext) { return .encrypted }
        if otherAudioExts.contains(ext) { return .otherAudio }
        return .nonAudio
    }

    static func probeAsset(url: URL, ext: String) async -> TrackProbeResult {
        let asset = AVURLAsset(url: url)

        do {
            let durationTime = try await asset.load(.duration)
            let rawSeconds = CMTimeGetSeconds(durationTime)
            let duration = (rawSeconds.isFinite && rawSeconds > 0) ? rawSeconds : 0

            let commonMetadata = try await asset.load(.commonMetadata)
            let allMetadata = try await asset.load(.metadata)
            let tracks = try await asset.load(.tracks)

            let title = await extractString(from: commonMetadata, key: .commonKeyTitle)
            let artist = await extractString(from: commonMetadata, key: .commonKeyArtist)
            let album = await extractString(from: commonMetadata, key: .commonKeyAlbumName)
            let albumArtist = await extractAlbumArtist(common: commonMetadata, all: allMetadata)

            let commonArtwork = AVMetadataItem.metadataItems(
                from: commonMetadata,
                filteredByIdentifier: .commonIdentifierArtwork
            )
            let allArtwork = allMetadata.filter { $0.commonKey == .commonKeyArtwork }
            let hasArtwork = !commonArtwork.isEmpty || !allArtwork.isEmpty
            let artworkFromCommon = !commonArtwork.isEmpty

            var sampleRate: Int?
            var channels: Int?
            if let audioTrack = tracks.first(where: { $0.mediaType == .audio }),
               let descriptions = try? await audioTrack.load(.formatDescriptions),
               let firstDesc = descriptions.first,
               let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(firstDesc)?.pointee {
                sampleRate = Int(asbd.mSampleRate)
                channels = Int(asbd.mChannelsPerFrame)
            }

            var mojibake: [MojibakeSample] = []
            let fields: [(String, String?)] = [
                ("title", title),
                ("artist", artist),
                ("albumArtist", albumArtist),
                ("album", album)
            ]
            for (fieldName, value) in fields {
                if let value, let reason = detectMojibake(value) {
                    mojibake.append(MojibakeSample(
                        path: url.path,
                        field: fieldName,
                        value: value,
                        reason: reason
                    ))
                }
            }

            return TrackProbeResult(
                path: url.path,
                ext: ext,
                loadSucceeded: true,
                errorMessage: nil,
                duration: duration,
                title: title,
                artist: artist,
                albumArtist: albumArtist,
                album: album,
                hasArtwork: hasArtwork,
                artworkFromCommon: artworkFromCommon,
                sampleRate: sampleRate,
                channels: channels,
                mojibakeSamples: mojibake
            )
        } catch {
            return TrackProbeResult(
                path: url.path,
                ext: ext,
                loadSucceeded: false,
                errorMessage: error.localizedDescription,
                duration: 0,
                title: nil,
                artist: nil,
                albumArtist: nil,
                album: nil,
                hasArtwork: false,
                artworkFromCommon: false,
                sampleRate: nil,
                channels: nil,
                mojibakeSamples: []
            )
        }
    }

    static func extractString(from items: [AVMetadataItem], key: AVMetadataKey) async -> String? {
        let matched = items.filter { $0.commonKey == key }
        for item in matched {
            if let str = try? await item.load(.stringValue) {
                let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    static func extractAlbumArtist(common: [AVMetadataItem], all: [AVMetadataItem]) async -> String? {
        let identifiers: [AVMetadataIdentifier] = [
            .iTunesMetadataAlbumArtist,
            .id3MetadataBand
        ]
        for identifier in identifiers {
            let matched = AVMetadataItem.metadataItems(from: all, filteredByIdentifier: identifier)
            for item in matched {
                if let str = try? await item.load(.stringValue) {
                    let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { return trimmed }
                }
            }
        }

        // Fallback for Vorbis comments / FLAC / custom keys (e.g. ALBUMARTIST, aART, TPE2)
        for item in all {
            let keyDesc = (item.key as? String ?? "").lowercased()
            let idDesc = (item.identifier?.rawValue ?? "").lowercased()
            if keyDesc == "albumartist" || keyDesc == "album artist" || keyDesc == "aart" || keyDesc == "tpe2"
                || idDesc.contains("albumartist") || idDesc.contains("tpe2") || idDesc.contains("aart") {
                if let str = try? await item.load(.stringValue) {
                    let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { return trimmed }
                }
            }
        }
        return nil
    }

    static func detectMojibake(_ text: String) -> String? {
        if text.contains("\u{FFFD}") {
            return "Contains U+FFFD replacement character"
        }

        var c1Count = 0
        var latin1ExtCount = 0
        var hasCJK = false

        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x0080...0x009F).contains(v) {
                c1Count += 1
            } else if (0x00C0...0x00FF).contains(v) {
                latin1ExtCount += 1
            } else if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) {
                hasCJK = true
            }
        }

        if c1Count > 0 {
            return "Contains C1 control chars (likely misinterpreted encoding)"
        }
        if !hasCJK && latin1ExtCount >= 2 {
            return "Multiple Latin-1 supplement chars without CJK (likely GBK/UTF-8 mojibake)"
        }
        return nil
    }

    static func printReport(
        rootPath: String,
        totalFiles: Int,
        zeroByteFiles: Int,
        walkDuration: Duration,
        probeDuration: Duration,
        categoryCounts: [FileCategory: Int],
        extCounts: [String: Int],
        results: [TrackProbeResult]
    ) {
        let probeSeconds = durationSeconds(probeDuration)
        let throughput = probeSeconds > 0 ? Double(results.count) / probeSeconds : 0

        print("============================================================")
        print("SPIKE PHASE 0 - SCAN & METADATA REPORT")
        print("============================================================")
        print("Root Directory : \(rootPath)")
        print("Total Files    : \(totalFiles) (0-byte files: \(zeroByteFiles))")
        print("Walk Time      : \(formatDuration(walkDuration))")
        print("Probe Count    : \(results.count) tracks")
        print("Probe Time     : \(formatDuration(probeDuration)) (\(String(format: "%.1f", throughput)) tracks/sec)")
        print("")

        print("--- Category Distribution ---")
        let orderedCategories: [FileCategory] = [.supportedAudio, .encrypted, .otherAudio, .nonAudio]
        for cat in orderedCategories {
            let count = categoryCounts[cat] ?? 0
            let pct = totalFiles > 0 ? Double(count) * 100.0 / Double(totalFiles) : 0
            print(String(format: "  %-26s : %6d (%5.1f%%)", (cat.rawValue as NSString).utf8String!, count, pct))
        }
        print("")

        print("--- Extension Distribution (Top 25) ---")
        for (ext, count) in extCounts.sorted(by: { $0.value > $1.value }).prefix(25) {
            print(String(format: "  %-12s : %6d", (ext as NSString).utf8String!, count))
        }
        print("")

        var byFormat: [String: FormatAggregate] = [:]
        var failedSamples: [TrackProbeResult] = []
        var missingTitleSamples: [TrackProbeResult] = []
        var allMojibake: [MojibakeSample] = []

        for r in results {
            var agg = byFormat[r.ext] ?? FormatAggregate()
            agg.count += 1
            if !r.loadSucceeded {
                agg.loadFailed += 1
                if failedSamples.count < 10 { failedSamples.append(r) }
            } else {
                if r.duration <= 0 { agg.durationInvalid += 1 }
                if r.title == nil {
                    agg.missingTitle += 1
                    if missingTitleSamples.count < 10 { missingTitleSamples.append(r) }
                }
                if r.artist == nil { agg.missingArtist += 1 }
                if r.albumArtist == nil { agg.missingAlbumArtist += 1 }
                if r.album == nil { agg.missingAlbum += 1 }
                if r.hasArtwork { agg.artworkFound += 1 }
                if r.artworkFromCommon { agg.artworkFromCommon += 1 }
            }
            byFormat[r.ext] = agg
            allMojibake.append(contentsOf: r.mojibakeSamples)
        }

        print("--- AVURLAsset Metadata Accuracy by Format ---")
        print("  Ext    | Total | Fail | Dur=0 | NoTitle | NoArtist | NoAlbArt | NoAlbum | ArtworkRate")
        print("  -------+-------+------+-------+---------+----------+----------+---------+------------")
        for (ext, agg) in byFormat.sorted(by: { $0.value.count > $1.value.count }) {
            let okCount = max(1, agg.count - agg.loadFailed)
            let artPct = Double(agg.artworkFound) * 100.0 / Double(okCount)
            print(String(
                format: "  %-6s | %5d | %4d | %5d | %7d | %8d | %8d | %7d | %5.1f%% (%d)",
                (ext.uppercased() as NSString).utf8String!,
                agg.count, agg.loadFailed, agg.durationInvalid,
                agg.missingTitle, agg.missingArtist, agg.missingAlbumArtist, agg.missingAlbum,
                artPct, agg.artworkFound
            ))
        }
        print("")

        if !failedSamples.isEmpty {
            print("--- Failed AVURLAsset Loads (up to 10) ---")
            for s in failedSamples {
                print("  [\(s.ext)] \(s.path)")
                print("     Error: \(s.errorMessage ?? "unknown")")
            }
            print("")
        }

        if !missingTitleSamples.isEmpty {
            print("--- Missing Title Samples (up to 10) ---")
            for s in missingTitleSamples {
                print("  [\(s.ext)] \(s.path)")
            }
            print("")
        }

        print("--- Chinese Mojibake / Encoding Issues: \(allMojibake.count) field(s) detected ---")
        for sample in allMojibake.prefix(20) {
            print("  [\(sample.field)] \"\(sample.value)\" (\(sample.reason))")
            print("     File: \(sample.path)")
        }
        if allMojibake.count > 20 {
            print("  ... and \(allMojibake.count - 20) more.")
        }
        print("============================================================")
    }

    static func durationSeconds(_ d: Duration) -> Double {
        let (seconds, attoseconds) = d.components
        return Double(seconds) + Double(attoseconds) / 1e18
    }

    static func formatDuration(_ d: Duration) -> String {
        String(format: "%.2fs", durationSeconds(d))
    }
}
