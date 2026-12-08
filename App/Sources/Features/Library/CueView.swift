import AppKit
import Core
import SwiftUI
import UniformTypeIdentifiers

public struct ResolvedCueAlbum: Identifiable, Hashable, Sendable {
    public let id: String
    public let cueURL: URL
    public let sheet: CueSheet
    public let audioURL: URL?

    public var displayTitle: String {
        sheet.albumTitle.isEmpty ? cueURL.deletingPathExtension().lastPathComponent : sheet.albumTitle
    }
}

public struct CueView: View {
    @Bindable var store: LibraryStore
    @Bindable var coordinator: PlayerCoordinator

    @State private var cueAlbums: [ResolvedCueAlbum] = []
    @State private var selectedAlbum: ResolvedCueAlbum?

    public init(store: LibraryStore, coordinator: PlayerCoordinator) {
        self.store = store
        self.coordinator = coordinator
    }

    public var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                HStack {
                    Text("CUE 分轨 (\(cueAlbums.count))")
                        .font(.headline)
                    Spacer()
                    Button {
                        openCueFile()
                    } label: {
                        Image(systemName: "folder.badge.plus")
                    }
                    .buttonStyle(.borderless)
                    .help("打开 .cue 文件…")

                    Button {
                        discoverCueFiles()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .help("从已添加目录刷新 .cue")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

                Divider()

                if cueAlbums.isEmpty {
                    ContentUnavailableView(
                        "未发现 CUE 分轨",
                        systemImage: "opticaldisc",
                        description: Text("点击右上角刷新目录中的 .cue，或手动打开 .cue 文件。")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(cueAlbums, selection: $selectedAlbum) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.displayTitle)
                                .lineLimit(1)
                            Text("\(item.sheet.albumPerformer.isEmpty ? "未知艺术家" : item.sheet.albumPerformer) · \(item.sheet.tracks.count) 轨")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .tag(item)
                    }
                    .listStyle(.sidebar)
                }
            }
            .frame(minWidth: 220, idealWidth: 260, maxWidth: 340, maxHeight: .infinity)

            cueDetail
                .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("CUE 分轨")
        .onAppear {
            if cueAlbums.isEmpty {
                discoverCueFiles()
            }
        }
    }

    @ViewBuilder
    private var cueDetail: some View {
        if let album = selectedAlbum {
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(album.displayTitle)
                            .font(.title3)
                            .fontWeight(.semibold)
                        if let audioURL = album.audioURL {
                            Text("关联音频: \(audioURL.lastPathComponent)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("未找到关联音频文件: \(album.sheet.tracks.first?.fileName ?? "")")
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                    Spacer()
                }
                .padding(14)

                Divider()

                List {
                    ForEach(album.sheet.tracks) { track in
                        HStack {
                            Text(String(format: "%02d", track.trackNumber))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .frame(width: 26, alignment: .trailing)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .lineLimit(1)
                                Text(track.performer.isEmpty ? "未知艺术家" : track.performer)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text(formatTimestamp(track.startTimeSeconds))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            playCueTrack(track, in: album)
                        }
                    }
                }
                .listStyle(.inset)
            }
        } else {
            ContentUnavailableView("选择一个 CUE 专辑", systemImage: "opticaldisc")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func discoverCueFiles() {
        let roots = store.scanRoots
        Task.detached(priority: .userInitiated) {
            var found: [ResolvedCueAlbum] = []
            for root in roots {
                let rootURL = URL(fileURLWithPath: root.path, isDirectory: true)
                guard let enumerator = FileManager.default.enumerator(
                    at: rootURL,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]
                ) else { continue }

                while let fileURL = enumerator.nextObject() as? URL {
                    if fileURL.pathExtension.lowercased() == "cue",
                       let resolved = Self.loadCueAlbumOffMain(at: fileURL) {
                        found.append(resolved)
                    }
                }
            }
            let sorted = found.sorted { $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending }
            await MainActor.run {
                cueAlbums = sorted
                if selectedAlbum == nil {
                    selectedAlbum = sorted.first
                }
            }
        }
    }

    private func openCueFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: "cue") ?? .plainText]
        if panel.runModal() == .OK, let url = panel.url,
           let resolved = Self.loadCueAlbumOffMain(at: url) {
            if !cueAlbums.contains(where: { $0.id == resolved.id }) {
                cueAlbums.insert(resolved, at: 0)
            }
            selectedAlbum = resolved
        }
    }

    private nonisolated static func loadCueAlbumOffMain(at cueURL: URL) -> ResolvedCueAlbum? {
        guard let data = try? Data(contentsOf: cueURL),
              let content = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .gb18030),
              let sheet = CueSheetParser.parse(content) else {
            return nil
        }

        let folder = cueURL.deletingLastPathComponent()
        let audioURL: URL?
        if let firstFile = sheet.tracks.first?.fileName, !firstFile.isEmpty {
            let candidate = folder.appendingPathComponent(firstFile)
            audioURL = FileManager.default.fileExists(atPath: candidate.path) ? candidate : nil
        } else {
            audioURL = nil
        }

        return ResolvedCueAlbum(id: cueURL.path, cueURL: cueURL, sheet: sheet, audioURL: audioURL)
    }

    private func playCueTrack(_ cueTrack: CueTrack, in album: ResolvedCueAlbum) {
        guard let audioURL = album.audioURL else { return }
        let row = TrackRow(
            id: Int64(abs(cueTrack.id.hashValue) + 1_000_000_000),
            title: cueTrack.title,
            artist: cueTrack.performer,
            album: album.displayTitle,
            duration: 0,
            artworkHash: nil,
            dateAdded: Date(),
            rootPath: audioURL.deletingLastPathComponent().path,
            relativePath: audioURL.lastPathComponent,
            fileExtension: audioURL.pathExtension.lowercased(),
            sampleRate: nil
        )
        coordinator.playback.play(track: row, startTime: cueTrack.startTimeSeconds)
    }

    private func formatTimestamp(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

private extension String.Encoding {
    static let gb18030 = String.Encoding(
        rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        )
    )
}
