import Core
import SwiftUI

public struct LyricsPopoverView: View {
    @Bindable var coordinator: PlayerCoordinator
    @State private var lyrics: ParsedLyrics?
    @State private var loadedTrackId: Int64?

    public init(coordinator: PlayerCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        let track = coordinator.playback.currentTrack
        let activeIdx = lyrics?.activeLineIndex(at: coordinator.playback.currentTime)

        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(track?.title ?? "歌词")
                        .font(.headline)
                        .lineLimit(1)
                    if let artist = track?.artist, !artist.isEmpty {
                        Text(artist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            if track == nil {
                ContentUnavailableView("未在播放", systemImage: "quote.bubble")
            } else if let lyrics, !lyrics.lines.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(lyrics.lines) { line in
                                let isActive = (line.id == activeIdx)
                                Text(line.text)
                                    .font(isActive ? .headline.weight(.semibold) : .callout)
                                    .foregroundStyle(isActive ? Color.accentColor : Color.secondary.opacity(0.8))
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(isActive ? Color.accentColor.opacity(0.08) : Color.clear)
                                            .padding(.horizontal, 10)
                                    )
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        if let t = line.time {
                                            coordinator.playback.seek(to: t)
                                        }
                                    }
                                    .id(line.id)
                            }
                        }
                        .padding(.vertical, 16)
                    }
                    .onChange(of: activeIdx) { _, newIdx in
                        if let newIdx {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                proxy.scrollTo(newIdx, anchor: .center)
                            }
                        }
                    }
                }
            } else {
                ContentUnavailableView(
                    "暂无歌词",
                    systemImage: "quote.bubble",
                    description: Text("未找到同目录 .lrc 文件或内嵌歌词。")
                )
            }
        }
        .frame(width: 340, height: 400)
        .task(id: track?.id) {
            guard let track else {
                lyrics = nil
                loadedTrackId = nil
                return
            }
            if loadedTrackId == track.id { return }
            loadedTrackId = track.id
            let url = URL(fileURLWithPath: track.fullPath)
            lyrics = await LyricsLoader.loadLyrics(for: url)
        }
    }
}
