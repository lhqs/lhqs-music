import AppKit
import Core
import SwiftUI

public struct TrackDetailSheet: View {
    let track: TrackRow
    @Bindable var store: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var title: String = ""
    @State private var artist: String = ""
    @State private var albumArtist: String = ""
    @State private var album: String = ""
    @State private var yearText: String = ""
    @State private var trackNumberText: String = ""
    @State private var discNumberText: String = ""
    @State private var sources: [AudioFileSourceRow] = []
    @State private var waveformPeaks: [Float] = []
    @State private var isAnalyzingWaveform = false

    public init(track: TrackRow, store: LibraryStore) {
        self.track = track
        self.store = store
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ArtworkThumbnailView(
                    artworkHash: track.artworkHash,
                    artworkCache: store.artworkCache,
                    size: 64
                )
                VStack(alignment: .leading, spacing: 4) {
                    Text(track.title)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                    Text(track.artist.isEmpty ? "未知艺术家" : track.artist)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button("关闭") { dismiss() }
            }
            .padding(16)

            Divider()

            Form {
                Section("音频波形") {
                    if isAnalyzingWaveform {
                        HStack {
                            ProgressView()
                                .controlSize(.small)
                            Text("正在分析波形…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(height: 44)
                    } else if waveformPeaks.isEmpty {
                        Text("无法生成波形预览")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        WaveformBarsView(peaks: waveformPeaks)
                            .frame(height: 48)
                    }
                }

                Section("标签编辑（仅更新本地索引库）") {
                    TextField("标题", text: $title)
                    TextField("艺术家", text: $artist)
                    TextField("专辑艺术家", text: $albumArtist)
                    TextField("专辑", text: $album)
                    HStack {
                        TextField("年份", text: $yearText)
                        TextField("音轨号", text: $trackNumberText)
                        TextField("碟号", text: $discNumberText)
                    }
                    HStack {
                        Spacer()
                        Button("保存标签") {
                            store.updateTrackMetadata(
                                trackId: track.id,
                                title: title,
                                artist: artist,
                                albumArtist: albumArtist,
                                album: album,
                                year: Int(yearText),
                                trackNumber: Int(trackNumberText),
                                discNumber: Int(discNumberText)
                            )
                            dismiss()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                Section("关联音源 (\(sources.count))") {
                    ForEach(sources) { src in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(src.relativePath)
                                    .font(.callout)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text(sourceMetaSummary(src))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("在 Finder 中显示") {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: src.fullPath)])
                            }
                            .buttonStyle(.link)
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 560, height: 560)
        .onAppear {
            loadInitialData()
        }
        .task {
            isAnalyzingWaveform = true
            waveformPeaks = await WaveformAnalyzer.analyze(url: URL(fileURLWithPath: track.fullPath), bucketCount: 80)
            isAnalyzingWaveform = false
        }
    }

    private func loadInitialData() {
        if let rec = store.fetchTrackRecord(id: track.id) {
            title = rec.title
            artist = rec.artist
            albumArtist = rec.albumArtist
            album = rec.album
            yearText = rec.year.map(String.init) ?? ""
            trackNumberText = rec.trackNumber.map(String.init) ?? ""
            discNumberText = rec.discNumber.map(String.init) ?? ""
        } else {
            title = track.title
            artist = track.artist
            album = track.album
        }
        sources = store.fetchAudioSources(forTrackId: track.id)
    }

    private func sourceMetaSummary(_ src: AudioFileSourceRow) -> String {
        var parts = [src.fileExtension.uppercased(), src.formattedSize]
        if let sr = src.sampleRate { parts.append("\(sr)Hz") }
        if let br = src.bitrate { parts.append("\(br)kbps") }
        if let ch = src.channels { parts.append("\(ch)ch") }
        return parts.joined(separator: " · ")
    }
}

private struct WaveformBarsView: View {
    let peaks: [Float]

    var body: some View {
        GeometryReader { geo in
            let count = max(peaks.count, 1)
            let spacing: CGFloat = 2
            let barWidth = max(1, (geo.size.width - CGFloat(count - 1) * spacing) / CGFloat(count))
            HStack(alignment: .center, spacing: spacing) {
                ForEach(Array(peaks.enumerated()), id: \.offset) { _, peak in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Color.accentColor.opacity(0.8))
                        .frame(width: barWidth, height: max(3, CGFloat(peak) * geo.size.height))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }
}
