import AppKit
import SwiftUI

@main @MainActor struct Plates {
    static func main() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        let cache = try ArtworkCache(cacheDirectory: URL(fileURLWithPath: ".build/art"))
        let store = LibraryStore(db: try DatabaseManager(), artworkCache: cache, enableWatcherAndStartupScan: false)
        let player = PlayerCoordinator()
        func run(_ seconds: Double) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
        run(0.4)
        let titles = "暮色航线 晨雾 漂浮 信号 海岸公路 星与尘 水面以下 南方以南 潮汐 失重 远山 光的来处 风停之后 漫游 旧雨 入夜".components(separatedBy: " ")
        let albums = "Afterglow Mist Orbit Radio Coast Stardust Below 南方 潮汐 Gravity 叠嶂 Prism 风停之后 游园 Rain 夜曲".components(separatedBy: " ")
        let artists = "离岛 林秋 Kaito 三月 远行者 NOVA Lune 青禾 岸屿 Alta 林秋 白塔 青禾 木川 离岛 岸屿".components(separatedBy: " ")
        var rows = [TrackRow]()
        for i in titles.indices {
            let duration = Double(182 + (i*37)%113)
            rows.append(TrackRow(id: Int64(i+1), title: titles[i], artist: artists[i], album: albums[i], duration: duration, artworkHash: String(i), rootPath: cache.cacheDirectory.path, relativePath: "demo.flac", fileExtension: ["flac","m4a","wav","mp3"][i%4]))
        }
        store.trackRows = rows
        store.trackCount = rows.count
        store.albums = rows.map { AlbumGroup(album: $0.album, albumArtist: $0.artist, year: nil, trackCount: 1, totalDuration: $0.duration, artworkHash: $0.artworkHash) }
        store.isInitialLoading = false
        store.isSecondaryLoading = false
        let p = player.playback
        let win = NSWindow(contentRect: .init(x: 0,y: 0,width: 1200,height: 720), styleMask: [.borderless], backing: .buffered, defer: false)
        win.backgroundColor = .windowBackgroundColor
        func take<V: View>(_ name: String, _ view: V, _ w: CGFloat = 1200, _ h: CGFloat = 720) throws {
            let host = NSHostingView(rootView: view.frame(width: w,height: h).environment(\.locale, Locale(identifier: "zh_CN")).environment(\.colorScheme,.dark))
            win.setContentSize(.init(width:w,height:h))
            win.contentView = host
            host.layoutSubtreeIfNeeded()
            run(0.55)
            host.displayIfNeeded()
            let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/\(name).png"))
            print(name,rep.pixelsWide,rep.pixelsHigh)
        }
        try take("warmup", LibraryView(store:store, coordinator:player))
        try take("albums", AppShellView(store: store, coordinator: player).background(Color(white:0.115)))
        for q in ["","c","ch","cha","chao","chaoxi"] {
            store.searchQuery = q
            store.trackRows = rows.filter { q.isEmpty || TextNormalizer.buildSearchText(title: $0.title, artist: $0.artist, album: $0.album).contains(q) }
            try take("lib"+q, LibraryView(store:store, coordinator:player))
        }
        p.currentTrack = rows[8]
        p.duration = rows[8].duration
        p.status = .playing
        let lines = ["灯火落在海面","风把夜色吹远","沿着旧日的海岸","我听见潮汐","一遍一遍","唱着那年的夏天","月光停在窗前","等下一班船","带我回到从前"]
        p.currentLyrics = ParsedLyrics(lines: lines.enumerated().map { LyricLine(id:$0.offset,time:Double($0.offset)*2.5+82,text:$0.element) }, isSynced:true)
        let prefs = UserDefaults(suiteName: "lhqsFilm.\(UUID())")!
        for (idx,layout,style) in [(3,"标准","琥珀胶片"),(4,"歌词","极光律动"),(5,"律动","美术馆纸韵"),(6,"黑胶","星尘微光")] {
            prefs.set(layout,forKey:"immersiveLayoutMode")
            prefs.set(style,forKey:"immersiveVisualStyle")
            p.activeLyricIndex = idx
            p.activeLyricText = lines[idx]
            p.uiProgressTime = Double(idx)*2.5+82
            p.currentTime = p.uiProgressTime
            try take("stage\(idx)", ImmersiveNowPlayingView(coordinator:player,artworkCache:cache,onClose:{}).defaultAppStorage(prefs),1280,720)
        }
    }
}
