# lhqs-music 项目上下文文档（Project Context）

> 本文档用于在多个开发会话之间同步核心架构设计、开发目标、阶段进展、已验证结论与待决策事项，作为新会话的快速基线参考。

---

## 1. 项目概述与核心目标

- **产品定位**：面向 macOS 的原生轻量本地音乐播放器（首发平台 macOS），汇集来自 QQ 音乐、网易云音乐等平台已下载到本地的个人收藏。
- **核心特性**：
  - 非破坏性原则：绝不修改、移动或删除用户原始音频文件；索引、播放状态与封面缩略图保存在应用自有目录（`~/Library/Application Support/lhqs-music/` 与 `~/Library/Caches/lhqs-music/`）。
  - 万级曲库流畅体验：冷启动 < 500ms、中文搜索 < 50ms（支持 1–2 字及繁简变体）、大列表滚动流畅、后台扫描时播放连续。
  - 异常与加密文件隔离：`.ncm` / `.qmc*` / `.mflac` / `.mgg` 等加密格式与损坏文件不污染主歌曲列表，统一进入独立的异常/未支持视图并支持在 Finder 中定位。

---

## 2. 技术架构基线

- **技术栈**：原生 Swift 6 + SwiftUI + AVFoundation + SQLite（GRDB）+ FSEvents + MediaPlayer。
- **并发边界**：
  - UI 状态与 `PlaybackController` 运行在 `@MainActor`（或独立 `actor`）。
  - `AudioEngine` 封装在独立串行队列，音频回调路径禁止访问 SQLite 或阻塞等待；通过递增 `scheduleToken` 丢弃过期回调。
  - 扫描器使用有界并发（`TaskGroup`，并发度 4–8），元数据分批事务写入 SQLite。
- **核心数据表（Migration v1）**：`scan_roots`、`tracks`、`audio_files`、`playback_state`（阶段 1–3 按 `tracks` 1:1 `audio_files` 简化）。
- **参考文档**：
  - [local-music-player-design.md](./local-music-player-design.md)
  - [implementation-plan.md](./implementation-plan.md)

---

## 3. 当前阶段与进度

- **当前阶段**：**阶段 0–6 全部交付完成**（macOS 本地音乐播放器全功能、沉浸舞台与全链路极限性能优化均已落盘并打包）
- **已完成（阶段 0：T0.1–T0.4）**：
  - 创建独立 Swift Package 命令行工具 [Tools/SpikeCLI](../Tools/SpikeCLI/Package.swift)（`SpikeCLI.swift`、`ScanCommand.swift`、`PlayTestCommand.swift`）。
  - 使用 `/Users/lhqs/Music/网易云音乐`（1,598 文件：244 MP3、294 `.ncm`、534 `.lrc`、524 `.jpg`、2 `.tmp`）完成实测：
    - `AVURLAsset` 解析 244 首 MP3 耗时 `0.25s`（`957.3 tracks/sec`），0 失败、0 乱码；缺失 title/artist 3 首（1.2%）、`albumArtist` 缺失 244 首、内嵌封面 109 首（44.7%）。
    - `AVAudioEngine` + `AVAudioPlayerNode` 完成 48kHz / 44.1kHz 自动切换与 `duration - 0.05s` / `duration - 0.001s` 边界保护验证。
  - 已将阶段 0 决策回写至 `docs/local-music-player-design.md` 与 `docs/implementation-plan.md`。
- **已完成（阶段 1 — M1.1 工程骨架与数据库层）**：
  - 创建 [App/Package.swift](../App/Package.swift)（`Core`、`Features`、`LhqMusicApp`、`CoreTests`），接入 GRDB 7.8.0。
  - 实现 [AppPaths.swift](../App/Sources/Core/Database/AppPaths.swift)、[DatabaseManager.swift](../App/Sources/Core/Database/DatabaseManager.swift)（WAL 模式、`PRAGMA foreign_keys = ON`、`Migration v1`）、[Models.swift](../App/Sources/Core/Database/Models.swift)。
  - 实现 [ScanRootRepository.swift](../App/Sources/Core/Database/ScanRootRepository.swift)、[TrackRepository.swift](../App/Sources/Core/Database/TrackRepository.swift)、[AudioFileRepository.swift](../App/Sources/Core/Database/AudioFileRepository.swift) 及 [DatabaseRepositoryTests.swift](../App/Tests/CoreTests/DatabaseRepositoryTests.swift)（3/3 单测通过）。
- **已完成（阶段 1 — M1.2 目录扫描、元数据提取与封面缓存）**：
  - 实现 [TextNormalizer.swift](../App/Sources/Core/TextNormalization/TextNormalizer.swift)（小写、全半角、繁简转换）。
  - 实现 [AudioFileClassifier.swift](../App/Sources/Core/Scanner/AudioFileClassifier.swift)、[MetadataReader.swift](../App/Sources/Core/Scanner/MetadataReader.swift)、[AVFoundationMetadataReader.swift](../App/Sources/Core/Scanner/AVFoundationMetadataReader.swift)（含文件名 `艺术家 - 歌名` 兜底与 `albumArtist -> artist` 回退）。
  - 实现 [ArtworkCache.swift](../App/Sources/Core/Scanner/ArtworkCache.swift)（SHA256 去重、同目录封面回退、ImageIO 缩略图生成）。
  - 实现 [LibraryScanner.swift](../App/Sources/Core/Scanner/LibraryScanner.swift)（有界并发 `TaskGroup`、批量事务入库、缺失文件标记、进度回调）。
  - 实现 [LibraryStore.swift](../App/Sources/Features/Settings/LibraryStore.swift) 与 [SettingsView.swift](../App/Sources/Features/Settings/SettingsView.swift)（`NSOpenPanel` 目录选择与扫描进度展示）。
  - 单元测试 [ScannerAndNormalizerTests.swift](../App/Tests/CoreTests/ScannerAndNormalizerTests.swift)（4/4 单测通过）。
- **已完成（阶段 1 — M1.3 歌曲列表、中文检索与异常文件视图）**：
  - 实现 [TrackRow.swift](../App/Sources/Core/Database/TrackRow.swift)（`TrackRow` 与 `AudioFileIssueRow`）及 `TrackRepository.fetchTrackRows` / `AudioFileRepository.fetchIssueRows`。
  - 实现 [ArtworkThumbnailView.swift](../App/Sources/Features/Library/ArtworkThumbnailView.swift)（`NSCache` 内存缓存缩略图）、[LibraryView.swift](../App/Sources/Features/Library/LibraryView.swift)（SwiftUI `Table` + 排序 + 100ms 防抖中文搜索 + 右键 Finder 定位）、[IssuesView.swift](../App/Sources/Features/Library/IssuesView.swift)（异常状态展示 + 一键在 Finder 中显示）。
  - 单元测试 [LibraryQueryTests.swift](../App/Tests/CoreTests/LibraryQueryTests.swift)（1/1 单测通过）。
- **已完成（阶段 1 — M1.4 播放引擎与播放控制器）**：
  - 实现 [AudioEngine.swift](../App/Sources/Core/Audio/AudioEngine.swift)（`AVFoundationAudioEngine` 独立串行队列、`scheduleToken`、动态格式重连、`AVAudioEngineConfigurationChange` 恢复、512 帧末尾边界保护）。
  - 实现 [PlaybackController.swift](../App/Sources/Core/Audio/PlaybackController.swift)（`@Observable @MainActor` 状态机、250ms 进度轮询、`loadGeneration` 防快速切歌竞态）。
  - 单元测试 [PlaybackControllerTests.swift](../App/Tests/CoreTests/PlaybackControllerTests.swift)（2/2 单测通过）。
- **已完成（阶段 1 — M1.5 播放队列与底部播放栏）**：
  - 实现 [QueueManager.swift](../App/Sources/Core/Audio/QueueManager.swift)（支持重复曲目 `QueueItem`、顺序/随机/列表循环/单曲循环、播放全部）与 [PlayerCoordinator.swift](../App/Sources/Core/Audio/PlayerCoordinator.swift)。
  - 实现 [PlayerBarView.swift](../App/Sources/Features/PlayerBar/PlayerBarView.swift)（封面、曲目信息、控制键、可拖动进度条、音量滑块、模式切换）与 [QueuePopoverView.swift](../App/Sources/Features/PlayerBar/QueuePopoverView.swift)（查看队列、点击跳转、移除单曲、清空）。
  - 集成至 [LibraryView.swift](../App/Sources/Features/Library/LibraryView.swift)（双击播放、播放全部、右键加入队列）与 [AppShellView.swift](../App/Sources/Features/AppShellView.swift)。
  - 单元测试 [QueueManagerTests.swift](../App/Tests/CoreTests/QueueManagerTests.swift)（2/2 单测通过，全部 12/12 通过）。
- **已完成（阶段 1 — M1.6 性能摸底基线）**：
  - 新增 [PerformanceBaselineTests.swift](../App/Tests/CoreTests/PerformanceBaselineTests.swift)：
    - 真实目录 `/Users/lhqs/Music/网易云音乐` 全量扫描入库 + 封面缩略图生成耗时 `4.75s`（入库 `244` 首、隔离 `.ncm` `294` 个、封面去重为 `99` 张）。
    - 万级曲库（10,000 条）冷启动打开 DB + 全量 `TrackRow` 拉取耗时 `368.80 ms`（`< 500ms`）；2 字中文搜索 `'晴天'` `8.76 ms`、繁体 `'葉惠美'` `8.15 ms`（`< 50ms`）。
- **已完成（阶段 2 — 2.1 分组浏览视图与 `.app` 打包）**：
  - 新增 [LibraryGroupModels.swift](../App/Sources/Core/Database/LibraryGroupModels.swift)（`AlbumGroup`、`ArtistGroup`、`FolderNode`、`FolderTreeBuilder`）及 `TrackRepository.fetchAlbums` / `fetchArtists` 查询。
  - 新增 [AlbumsView.swift](../App/Sources/Features/Library/AlbumsView.swift)、[ArtistsView.swift](../App/Sources/Features/Library/ArtistsView.swift)、[FoldersView.swift](../App/Sources/Features/Library/FoldersView.swift) 并接入 [AppShellView.swift](../App/Sources/Features/AppShellView.swift) 侧边栏。
  - 新增 [package-app.sh](../scripts/package-app.sh)，支持一键编译 Release 并打包生成可双击运行的 `dist/lhqs-music.app`（含 `Info.plist` 与 ad-hoc 签名）。
- **已完成（阶段 2 — 2.2 增量扫描与 `FSEvents` 目录监听）**：
  - 升级 [LibraryScanner.swift](../App/Sources/Core/Scanner/LibraryScanner.swift)：启动按 `fileSize + modifiedAt` 增量跳过未变更文件；按 `fileResourceId` 识别同盘重命名/移动并保留原 `track_id`；目录不可用时仅标记 `.offline` 不误标缺失。
  - 新增 [DirectoryWatcher.swift](../App/Sources/Core/Scanner/DirectoryWatcher.swift)（基于 `CoreServices` `FSEvents`，0.8s 事件合并防抖）并接入 [LibraryStore.swift](../App/Sources/Features/Settings/LibraryStore.swift)（启动增量核对 + 实时监听局部重扫）。
  - 单元测试 [IncrementalScanTests.swift](../App/Tests/CoreTests/IncrementalScanTests.swift)（2/2 单测通过，全部 14/14 功能单测通过）。
- **已完成（阶段 2 — 2.3 播放列表与播放历史）**：
  - 在 [DatabaseManager.swift](../App/Sources/Core/Database/DatabaseManager.swift) 新增 `Migration v2`（`playlists`、`playlist_items`、`play_history`）。
  - 新增 [PlaylistModels.swift](../App/Sources/Core/Database/PlaylistModels.swift)、[PlaylistRepository.swift](../App/Sources/Core/Database/PlaylistRepository.swift)、[PlayHistoryRepository.swift](../App/Sources/Core/Database/PlayHistoryRepository.swift) 并接入 [PlayerCoordinator.swift](../App/Sources/Core/Audio/PlayerCoordinator.swift) 自动记录播放历史。
  - 新增 [PlaylistsView.swift](../App/Sources/Features/Library/PlaylistsView.swift)、[RecentPlaysView.swift](../App/Sources/Features/Library/RecentPlaysView.swift) 并在 [LibraryView.swift](../App/Sources/Features/Library/LibraryView.swift) 右键菜单接入「添加到播放列表」。
  - 单元测试 [PlaylistAndHistoryTests.swift](../App/Tests/CoreTests/PlaylistAndHistoryTests.swift)（1/1 单测通过，全部 15/15 功能单测通过）。
- **已完成（阶段 2 — 2.4 状态恢复与中文拼音增强）**：
  - 升级 [TextNormalizer.swift](../App/Sources/Core/TextNormalization/TextNormalizer.swift)：基于 `CFStringTransform` 支持中文转拼音（全拼、无空格拼音与首字母缩写）检索及标题按拼音排序。
  - 新增 [PlaybackStateRepository.swift](../App/Sources/Core/Database/PlaybackStateRepository.swift)，并在 [QueueManager.swift](../App/Sources/Core/Audio/QueueManager.swift)、[AudioEngine.swift](../App/Sources/Core/Audio/AudioEngine.swift)、[PlaybackController.swift](../App/Sources/Core/Audio/PlaybackController.swift)、[PlayerCoordinator.swift](../App/Sources/Core/Audio/PlayerCoordinator.swift) 与 [LhqMusicApp.swift](../App/Sources/App/LhqMusicApp.swift) 实现队列、随机顺序、播放模式、音量与进度持久化及启动恢复。
  - 单元测试 [PinyinAndStatePersistenceTests.swift](../App/Tests/CoreTests/PinyinAndStatePersistenceTests.swift)（2/2 单测通过，全部 17/17 功能单测通过）。
- **已完成（阶段 3 — 3.1–3.2 系统媒体控制、快捷键与歌词）**：
  - 新增 [MediaRemoteController.swift](../App/Sources/Core/Audio/MediaRemoteController.swift)：接入 `MPRemoteCommandCenter`（播放/暂停/上/下一首/进度拖动）与 `MPNowPlayingInfoCenter`（曲目信息与封面同步）。
  - 在 [LhqMusicApp.swift](../App/Sources/App/LhqMusicApp.swift) 新增「播放控制」菜单与快捷键（`Space`、`Cmd+←/→`、`Cmd+↑/↓`）。
  - 新增 [LrcParser.swift](../App/Sources/Core/Audio/LrcParser.swift) 与 [LyricsPopoverView.swift](../App/Sources/Features/PlayerBar/LyricsPopoverView.swift)：支持同目录 `.lrc`（含 UTF-8 / GB18030）与内嵌歌词解析、同步高亮滚动与点击跳转。
  - 单元测试 [LrcParserTests.swift](../App/Tests/CoreTests/LrcParserTests.swift)（2/2 通过，全部 19/19 功能单测通过）。
- **已完成（阶段 3 — 3.3 无缝播放、淡入与 ReplayGain）**：
  - 新增 [ReplayGain.swift](../App/Sources/Core/Audio/ReplayGain.swift)（解析音轨/专辑 ReplayGain 标签并计算安全线性增益）。
  - 升级 [AudioEngine.swift](../App/Sources/Core/Audio/AudioEngine.swift)、[PlaybackController.swift](../App/Sources/Core/Audio/PlaybackController.swift)、[PlayerCoordinator.swift](../App/Sources/Core/Audio/PlayerCoordinator.swift) 与 [SettingsView.swift](../App/Sources/Features/Settings/SettingsView.swift)：支持同格式无缝预调度（Gapless）、平滑淡入（Fade-In）与 ReplayGain 开关。
  - 单元测试 [Stage3AudioEnhancementsTests.swift](../App/Tests/CoreTests/Stage3AudioEnhancementsTests.swift)（2/2 通过，全部 21/21 功能单测通过）。
- **已完成（阶段 4 — 格式与高级管理）**：
  - 激活 `tracks` 1:N `audio_files` 多音源关联与重复曲目合并：在 [TrackRepository.swift](../App/Sources/Core/Database/TrackRepository.swift) 与 [TrackRow.swift](../App/Sources/Core/Database/TrackRow.swift) 实现 `findDuplicateGroups`、`mergeDuplicateTracks`、`fetchAudioSources` 与 `updateMetadata`（标签编辑同步更新 `search_text` 与 `sort_title`），并在 [SettingsView.swift](../App/Sources/Features/Settings/SettingsView.swift) 提供一键去重合并。
  - 新增 [WaveformAnalyzer.swift](../App/Sources/Core/Audio/WaveformAnalyzer.swift) 与 [TrackDetailSheet.swift](../App/Sources/Features/Library/TrackDetailSheet.swift)：支持音频流式波形分析预览、本地标签编辑与 1:N 关联音源查看/定位。
  - 新增 [M3UPlaylistIO.swift](../App/Sources/Core/Database/M3UPlaylistIO.swift) 并在 [PlaylistsView.swift](../App/Sources/Features/Library/PlaylistsView.swift) 接入 M3U/M3U8 播放列表导入与导出。
  - 新增 [CueSheetParser.swift](../App/Sources/Core/Scanner/CueSheetParser.swift) 与 [CueView.swift](../App/Sources/Features/Library/CueView.swift)：支持 `.cue` 分轨自动发现/打开、解析与点击跳转播放。
  - 单元测试 [Stage4AdvancedFeaturesTests.swift](../App/Tests/CoreTests/Stage4AdvancedFeaturesTests.swift)（4/4 通过，全部 25/25 功能单测通过）。
- **已完成（阶段 5 — UI/UX 体验重构、Menu Bar 歌词与多模式沉浸播放器）**：
  - 新增共享组件 [PlayerDesignComponents.swift](../App/Sources/Features/Components/PlayerDesignComponents.swift)（`FormatBadge`、`InteractiveSeekBar`、`TrackListRow`）与升级 [ArtworkThumbnailView.swift](../App/Sources/Features/Library/ArtworkThumbnailView.swift)（自适应圆角、边框、阴影与渐变占位图），统一 [AlbumsView.swift](../App/Sources/Features/Library/AlbumsView.swift)、[ArtistsView.swift](../App/Sources/Features/Library/ArtistsView.swift)、[FoldersView.swift](../App/Sources/Features/Library/FoldersView.swift)、[PlaylistsView.swift](../App/Sources/Features/Library/PlaylistsView.swift) 与 [RecentPlaysView.swift](../App/Sources/Features/Library/RecentPlaysView.swift) 的列表交互与右键菜单，并修复 `HSplitView` 在空状态下的高度塌陷问题。
  - 优化主窗口与列表体验：[AppShellView.swift](../App/Sources/Features/AppShellView.swift) 侧边栏分组、角标、扫描进度与顶部工具栏皮肤切换；[LhqMusicApp.swift](../App/Sources/App/LhqMusicApp.swift) 启用 `.unifiedCompact` 紧凑顶部工具栏；[LibraryView.swift](../App/Sources/Features/Library/LibraryView.swift) 新增「随机」播放与右侧「操作」控制列；[PlayerBarView.swift](../App/Sources/Features/PlayerBar/PlayerBarView.swift) 升级为 `.regularMaterial` 底栏并支持一键静音与进入沉浸播放。
  - 新增主页自定义皮肤系统（`MainAppSkin`、`MainSkinPickerPopover`）：在 [PlayerDesignComponents.swift](../App/Sources/Features/Components/PlayerDesignComponents.swift)、[AppShellView.swift](../App/Sources/Features/AppShellView.swift) 与 [SettingsView.swift](../App/Sources/Features/Settings/SettingsView.swift) 支持 `跟随系统`、`极简纯白`、`静谧深灰`、`复古暖棕`、`森系薄荷`、`暮色紫韵` 6 套皮肤（联动窗口浅/深色外观、主强调色与详情区底色微染，持久化于 `@AppStorage("mainAppSkin")`）。
  - 新增 macOS 菜单栏状态与控制：在 [MenuBarPlayerView.swift](../App/Sources/Features/PlayerBar/MenuBarPlayerView.swift) 与 [LhqMusicApp.swift](../App/Sources/App/LhqMusicApp.swift)（`MenuBarExtra` + `MenuBarStatusLabel`）实现菜单栏实时动态歌词展示（暂停或无同步歌词时回退歌名）及迷你播放控制面板。
  - 新增全窗沉浸式播放器 [ImmersivePlayerView.swift](../App/Sources/Features/Components/ImmersivePlayerView.swift)（`ImmersiveNowPlayingView`、`PlayerModePopover`）：
    - 支持 **4 种独立布局模式**（`ImmersiveLayoutMode`：`标准`、`黑胶`含旋转唱片与联动唱臂、`歌词`全屏聚焦、`律动`动态空间编排歌词与背景回声字）。
    - 支持 **12 种动效舞台风格**（`ImmersiveVisualStyle`：`经典流光`、`神光模式`、`极光律动`、`星尘微光`、`节奏前线`、`声波脉冲`、`空间矩阵`、`液态霓虹`、`流星夜空`、`棱镜光栅`、`琥珀胶片`、`美术馆纸韵`），布局与风格均通过 `@AppStorage` 持久化。
  - 全量功能单测 `26/26` 通过，`dist/lhqs-music.app` 已同步更新。
- **已完成（阶段 6 — 全链路极限性能优化）**：
  - **文本标准化与百倍搜索引擎**：升级 [TextNormalizer.swift](../App/Sources/Core/TextNormalization/TextNormalizer.swift)（ASCII 零开销路径、非 ASCII 分段缓存、单次 `buildSearchAndSort` 消除重复 `CFStringTransform`），新增 [TrackLibrarySnapshot.swift](../App/Sources/Core/Database/TrackLibrarySnapshot.swift)（连续 UTF-8 `searchArena` + AVX2 `Darwin.memchr` 锚点检索，10k 曲库中文/繁体/拼音搜索从 `6.40–8.76 ms` 降至 **`0.05–0.09 ms`**，实现 **76x–128x** 提速）。
  - **SQLite 引擎与冷启动加速**：升级 [DatabaseManager.swift](../App/Sources/Core/Database/DatabaseManager.swift)（`synchronous=NORMAL`、`temp_store=MEMORY`、64MB `cache_size`、256MB `mmap_size`、`PRAGMA user_version` 跳过冷启动迁移事务、`Migration v3` 覆盖/排序索引）、[TrackRepository.swift](../App/Sources/Core/Database/TrackRepository.swift)（SQLite C API `sqlite3_step` 零反射行解码、去除 `GROUP BY` 临时 B-Tree、`julianday` 数值时间戳、按需 `fetchTrackRows(ids:)` 与预编译批量插入）、[AudioFileRepository.swift](../App/Sources/Core/Database/AudioFileRepository.swift)（单条 `ON CONFLICT DO UPDATE` 批量 upsert）与 [LibraryGroupModels.swift](../App/Sources/Core/Database/LibraryGroupModels.swift)（O(N) 邻接表 `FolderTreeBuilder`，10k 嵌套目录构建仅 `25.2 ms`）。
  - **零拷贝原生扫描器与全并发封面缓存**：新增 [FastMetadataReader.swift](../App/Sources/Core/Scanner/FastMetadataReader.swift)（直接 `pread` 解析 MP3 ID3v2/ID3v1 + Xing/VBRI/CBR、FLAC STREAMINFO/VORBIS_COMMENT/PICTURE、WAV RIFF、M4A/MP4 `moov/ilst`，异常文件无缝回退并行化的 [AVFoundationMetadataReader.swift](../App/Sources/Core/Scanner/AVFoundationMetadataReader.swift)）；将 [ArtworkCache.swift](../App/Sources/Core/Scanner/ArtworkCache.swift) 从串行 `actor` 改造为全并发 `Sendable` 类（内存 `knownHashes` + 并发去重 + 按目录 sidecar 缓存 + 小 JPEG 零重编码直写 + DCT 降采样）；升级 [LibraryScanner.swift](../App/Sources/Core/Scanner/LibraryScanner.swift)（按扩展名优先过滤、`stat` 16 字节 `dev/ino` 替代 `NSKeyedArchiver`、并发计算搜索文本、无 N+1 预编译批写入），真实目录全量扫描从 `4.75s` / `2.66s` 降至 **`0.80–1.16s`**，增量重扫仅 **`44–86 ms`**。
  - **切歌、歌词、波形与状态持久化低延迟**：升级 [PlaybackController.swift](../App/Sources/Core/Audio/PlaybackController.swift) 与 [ReplayGain.swift](../App/Sources/Core/Audio/ReplayGain.swift)（切歌不再阻塞等待 ReplayGain，改为原生快速读取+缓存并行生效）；新增 [PlaybackStateRepository.swift](../App/Sources/Core/Database/PlaybackStateRepository.swift) 轻量增量更新 `saveProgressAndControls`（`0.192 ms`，消除拖动音量/进度时的万级队列 JSON 重写）；升级 [QueueManager.swift](../App/Sources/Core/Audio/QueueManager.swift)（惰性 O(N) 原地洗牌）、[MediaRemoteController.swift](../App/Sources/Core/Audio/MediaRemoteController.swift)（异步缓存 `MPMediaItemArtwork`）、[LrcParser.swift](../App/Sources/Core/Audio/LrcParser.swift)（O(log N) 歌词二分查找 + 共享解析缓存）与 [WaveformAnalyzer.swift](../App/Sources/Core/Audio/WaveformAnalyzer.swift)（`Accelerate` `vDSP_maxmgv` 跨步采样 + 缓存，冷分析 `126 ms` / 缓存命中 `0.04 ms`）。
  - **SwiftUI 流畅度与零主线程阻塞**：重构 [ArtworkThumbnailView.swift](../App/Sources/Features/Library/ArtworkThumbnailView.swift)（纯内存同步快路径 + 后台预解码 `CGImage` + 共享 `CIContext` 48px 预模糊背景图）、[LibraryStore.swift](../App/Sources/Features/Settings/LibraryStore.swift)（单次异步启动加载消除 4x 重复全表拉取、0ms 即时搜索、O(1) 曲目/专辑/艺术家索引缓存）、[PlayerBarView.swift](../App/Sources/Features/PlayerBar/PlayerBarView.swift)（隔离 `PlayerBarSeekSection`）、[PlaylistsView.swift](../App/Sources/Features/Library/PlaylistsView.swift)、[CueView.swift](../App/Sources/Features/Library/CueView.swift)（后台枚举 `.cue`）与 [ImmersivePlayerView.swift](../App/Sources/Features/Components/ImmersivePlayerView.swift)（黑胶模式改用零 CPU 的 CoreAnimation GPU `CABasicAnimation`、移除律动模式与所有舞台高半径高斯模糊 `TimelineView`、通过 `WindowVisibilityObserver` 在窗口被遮挡/最小化/隐藏时自动暂停全部舞台动效、环境舞台帧率降至 12–16fps）。
  - **超低后台 CPU 与唤醒优化**：
    - 将歌词加载与当前句计算集中至 [PlaybackController.swift](../App/Sources/Core/Audio/PlaybackController.swift)（仅在歌词切句时更新 `activeLyricIndex`/`activeLyricText`，并拆出按整秒 `1Hz` 节流的 `uiProgressTime` 供进度条与时间文本订阅，歌词保持 `333ms` 同步），使 [LhqMusicApp.swift](../App/Sources/App/LhqMusicApp.swift) 菜单栏、[LyricsPopoverView.swift](../App/Sources/Features/PlayerBar/LyricsPopoverView.swift) 与 [ImmersivePlayerView.swift](../App/Sources/Features/Components/ImmersivePlayerView.swift) 彻底脱离高频 `currentTime` 重绘。
    - 升级 [PlayerDesignComponents.swift](../App/Sources/Features/Components/PlayerDesignComponents.swift) 的 `InteractiveSeekBar` 为固定容器 + GPU `.scaleEffect(x: progress)` 缩放（零 `.frame(width:)` AppKit AutoLayout 约束失效），并在 [AppShellView.swift](../App/Sources/Features/AppShellView.swift)、[PlayerBarView.swift](../App/Sources/Features/PlayerBar/PlayerBarView.swift) 与 [MenuBarPlayerView.swift](../App/Sources/Features/PlayerBar/MenuBarPlayerView.swift) 接入 `isObscured` 遮挡跳过（沉浸播放时暂停底层底栏进度订阅）与 `uiProgressTime`。
    - 将周期进度/音量状态持久化移至 [PlayerCoordinator.swift](../App/Sources/Core/Audio/PlayerCoordinator.swift) 后台串行队列（带版本号防乱序）。实测前台稳态 CPU 从 `22.5%` 压降至个位数、窗口遮挡后台播放降至 `~1.8%`、峰值内存从 `1.3 GB` 显著回落、黑胶主线程采样归零。
  - 全量功能单测 `26/26` 通过，Release 基准测试 `2/2` 通过，`dist/lhqs-music.app` 已重新打包签名。
- **已完成（启动骨架屏与快速调试运行优化）**：
  - **启动与列表加载骨架屏**：
    - 在 [LibraryStore.swift](../App/Sources/Features/Settings/LibraryStore.swift) 新增 `isInitialLoading` 与 `isSecondaryLoading` 状态标记，精准区分首次异步加载与真实空库状态（异常退出时同步复位避免卡死在骨架屏）。
    - 新增 [SkeletonViews.swift](../App/Sources/Features/Components/SkeletonViews.swift)：提供容器级单次 GPU 透明度呼吸动画（`SkeletonContainer`，尊重系统 `accessibilityReduceMotion`）及匹配各视图布局的骨架组件（`TrackTableSkeletonView`、`AlbumsGridSkeletonView`、`SplitListSkeletonView`、`TrackListSkeletonView`、`IssuesTableSkeletonView`）。
    - 接入 [LibraryView.swift](../App/Sources/Features/Library/LibraryView.swift)、[AlbumsView.swift](../App/Sources/Features/Library/AlbumsView.swift)、[ArtistsView.swift](../App/Sources/Features/Library/ArtistsView.swift)、[FoldersView.swift](../App/Sources/Features/Library/FoldersView.swift)、[PlaylistsView.swift](../App/Sources/Features/Library/PlaylistsView.swift)、[RecentPlaysView.swift](../App/Sources/Features/Library/RecentPlaysView.swift) 与 [IssuesView.swift](../App/Sources/Features/Library/IssuesView.swift)，并在艺术家/文件夹视图加载完成后自动选中首项。
  - **本地运行脚本提速**：升级 [package-app.sh](../scripts/package-app.sh) 支持 `BUILD_CONFIG`（默认 `release`），并将 [Makefile](../Makefile) 的 `make run` 切换为快速 Debug 增量打包运行（实测从 4–6 分钟 Release 全量重编降至 `14.46s`），新增 `make run-release` 保留 Release 打包运行；`make test` 26/26 全部通过。
- **工程化与可执行产物**：
  - [Makefile](../Makefile)：提供 `build`、`test`、`perf`、`icon`、`app`、`dmg`、`run`、`run-release`、`spike`、`clean` 一键命令。
  - [App/Resources/AppIcon.icns](../App/Resources/AppIcon.icns)（由 [scripts/generate-icon.swift](../scripts/generate-icon.swift) 生成）。
  - [dist/lhqs-music.app](../dist/lhqs-music.app)（含图标与签名，可双击运行）与 [dist/lhqs-music.dmg](../dist/lhqs-music.dmg)（由 [scripts/package-dmg.sh](../scripts/package-dmg.sh) 生成）。

---

## 4. 阶段 0 决策门禁（已锁定）

| 决策项 | 候选方案 | 当前状态 | 最终结论 |
| --- | --- | --- | --- |
| 1. macOS 最低支持版本 | macOS 14.0+ / macOS 15.0+ | **已锁定** | **`macOS 14.0+`（Sonoma）** |
| 2. 标签解析库选型 | `AVURLAsset` 沿用 / 引入 TagLib 等独立库 | **已锁定** | **阶段 1 沿用 `AVFoundation`（`AVURLAsset`）**，保持 `MetadataReader` 协议抽象 |
| 3. 分发与沙盒策略 | 非沙盒（本地/DMG） / App Sandbox + Bookmark | **已锁定** | **本地 / DMG 非沙盒开发**，保留 `bookmark_data` 字段 |
| 4. 格式白名单与加密隔离列表 | 白名单 + 加密隔离 | **已锁定** | 白名单：`mp3, flac, m4a, aac, wav, aiff, aif, alac, caf`；加密隔离：`ncm, qmc0, qmc3, qmcflac, qmcogg, mflac, mgg, mmp4, kgm, kgma, vpr, tm0, tm2, tm3, tm6, kwm`；`.lrc`/`.jpg`/`.tmp` 扫描忽略 |

---

## 5. 环境信息

- **OS**：macOS 15.1.1 (Build 24B91)
- **Swift**：Apple Swift 6.0.3 (x86_64-apple-macosx15.0)
