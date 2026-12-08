# 本地音乐播放器执行文档

本文是 [local-music-player-design.md](./local-music-player-design.md) 的配套执行计划，聚焦**工程结构、数据库初版 Schema、分阶段可落地的任务拆分、决策门禁与验收清单**，用于指导从阶段 0 到阶段 1（MVP）及后续迭代的实际开发。

---

## 1. 工程结构与模块约定

### 推荐目录结构

```text
lhqs-music/
├── docs/
│   ├── local-music-player-design.md   # 产品与架构设计
│   └── implementation-plan.md         # 本执行文档
├── Tools/
│   └── SpikeCLI/                      # 阶段 0 样本验证命令行工具（可独立运行）
└── App/                               # macOS 应用工程（Xcode Project + 本地 Swift Package）
    ├── Sources/
    │   ├── App/                       # 应用入口、依赖注入、全局状态、窗口与菜单
    │   ├── Core/
    │   │   ├── Database/              # GRDB 配置、Migrations、Record 模型、Repository
    │   │   ├── Scanner/               # 目录遍历、格式分类、MetadataReader、封面去重缓存
    │   │   ├── Audio/                 # AudioEngine 封装、PlaybackController、QueueManager
    │   │   └── TextNormalization/     # 大小写/全半角/繁简规范化（后续扩展拼音）
    │   └── Features/
    │       ├── Sidebar/               # 侧边栏导航
    │       ├── Library/               # 歌曲列表、搜索栏、异常/未支持文件视图
    │       ├── PlayerBar/             # 底部播放栏、进度条、音量、队列抽屉
    │       └── Settings/              # 音乐目录管理、扫描状态、存储统计
    └── Tests/                         # 单元测试（扫描、规范化、数据库、队列状态机）
```

### 核心工程约束

- **非破坏性原则**：绝不修改、移动或删除用户原始音频文件；索引数据库、封面缩略图与日志统一保存在 `~/Library/Application Support/lhqs-music/` 与 `~/Library/Caches/lhqs-music/`。
- **并发边界**：
  - UI 状态与 `PlaybackController` 运行在 `@MainActor`（或独立 `actor`）。
  - `AudioEngine` 封装在独立串行队列，不与 SwiftUI 视图直接耦合，音频回调路径禁止访问 SQLite 或阻塞等待。
  - 扫描器使用有界并发（如 `TaskGroup` 限制并发度为 4–8），元数据分批（如每 100–200 条）开启事务写入 SQLite。
- **阶段 1–3 简化约定**：数据库保留 `tracks` 与 `audio_files` 两张表，但阶段 1–3 业务逻辑按 1:1 维护，不在首版引入多音源合并逻辑。

---

## 2. 数据库初版 Schema（Migration v1）

阶段 1 直接落地以下核心表结构与索引，后续阶段通过增量 Migration 扩展：

```sql
-- 1. 扫描根目录
CREATE TABLE scan_roots (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    path TEXT NOT NULL UNIQUE,
    bookmark_data BLOB,
    status TEXT NOT NULL DEFAULT 'available', -- available | offline | unauthorized
    last_scanned_at DATETIME,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- 2. 曲目（逻辑歌曲信息）
CREATE TABLE tracks (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT NOT NULL,
    artist TEXT NOT NULL DEFAULT '',
    album_artist TEXT NOT NULL DEFAULT '',
    album TEXT NOT NULL DEFAULT '',
    year INTEGER,
    track_number INTEGER,
    disc_number INTEGER,
    duration REAL NOT NULL DEFAULT 0,
    artwork_hash TEXT,                        -- 封面内容 SHA256 前缀，用于去重缓存
    search_text TEXT NOT NULL DEFAULT '',     -- 规范化后的 title+artist+album，用于快速检索
    sort_title TEXT NOT NULL DEFAULT '',
    date_added DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- 3. 音频文件（物理文件映射与技术参数）
CREATE TABLE audio_files (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    scan_root_id INTEGER NOT NULL REFERENCES scan_roots(id) ON DELETE CASCADE,
    track_id INTEGER REFERENCES tracks(id) ON DELETE SET NULL,
    relative_path TEXT NOT NULL,
    file_resource_id BLOB,                    -- APFS fileResourceIdentifierKey
    file_size INTEGER NOT NULL,
    modified_at DATETIME NOT NULL,
    extension TEXT NOT NULL,
    codec TEXT,
    sample_rate INTEGER,
    bit_depth INTEGER,
    bitrate INTEGER,
    channels INTEGER,
    status TEXT NOT NULL DEFAULT 'ok',        -- ok | missing | unsupported | corrupted
    error_message TEXT,
    UNIQUE(scan_root_id, relative_path)
);

-- 4. 播放状态持久化（单行或键值）
CREATE TABLE playback_state (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    current_track_id INTEGER REFERENCES tracks(id) ON DELETE SET NULL,
    position_seconds REAL NOT NULL DEFAULT 0,
    volume REAL NOT NULL DEFAULT 1.0,
    play_mode TEXT NOT NULL DEFAULT 'sequential', -- sequential | shuffle | repeat_all | repeat_one
    queue_track_ids_json TEXT NOT NULL DEFAULT '[]',
    shuffled_track_ids_json TEXT,
    updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- 核心索引
CREATE INDEX idx_audio_files_root_status ON audio_files(scan_root_id, status);
CREATE INDEX idx_audio_files_track_id ON audio_files(track_id);
CREATE INDEX idx_tracks_search_text ON tracks(search_text);
CREATE INDEX idx_tracks_album_group ON tracks(album_artist, album, disc_number, track_number);
```

> 阶段 2 再通过 Migration v2 新增 `playlists`、`playlist_items`、`play_history` 以及拼音排序字段。

---

## 3. 分阶段任务清单

### 阶段 0：样本验证（Spike，0.5–1 天）

**目标**：用你本地真实音乐目录暴露未知风险，在正式写 UI 前锁定关键技术决策。

- [x] **T0.1 创建 `Tools/SpikeCLI`（Swift Package 命令行工具）**
  - 输入一个或多个音乐目录路径，递归遍历文件并统计扩展名分布（MP3 / FLAC / M4A / WAV / 其他 / 加密扩展名如 `.ncm`, `.qmc*`, `.mflac`, `.mgg`）。
- [x] **T0.2 实测元数据解析（`AVURLAsset`）**
  - 对样本目录跑一遍标题、艺术家、专辑艺术家、专辑、时长、内嵌封面提取。
  - 输出统计报告：总耗时、吞吐量（首/秒）、缺失标签比例、FLAC 封面提取成功率、中文乱码样本清单。
- [x] **T0.3 实测音频播放边界（`AVAudioEngine`）**
  - 准备 5–10 首不同格式/采样率样本（如 44.1kHz MP3、48kHz/96kHz FLAC、VBR MP3、M4A）。
  - 验证连续切歌、拖动到进度末尾、切换输出设备（如插拔耳机/切换扬声器）是否报错或无声。
- [x] **T0.4 输出验证结论并锁定 4 项决策（决策门禁）**
  1. **macOS 最低支持版本**：锁定 **`macOS 14.0+`（Sonoma）**。
  2. **标签解析库选择**：阶段 1 沿用 **`AVFoundation`（`AVURLAsset`）**（实测 244 首 MP3 吞吐 `957.3 tracks/sec`，0 失败、0 乱码；缺失标题/艺术家走文件名兜底，`album_artist` 缺失回退到 `artist`；保持 `MetadataReader` 协议抽象以便后续按需替换）。
  3. **分发方式**：先按 **本地 / DMG 非沙盒** 开发，数据库保留 `scan_roots.bookmark_data` 字段以便后续上架 App Store 时启用 App Sandbox。
  4. **格式白名单与加密文件隔离列表**：
     - 可解码白名单：`mp3`, `flac`, `m4a`, `aac`, `wav`, `aiff`, `aif`, `alac`, `caf`
     - 加密隔离列表：`ncm`, `qmc0`, `qmc3`, `qmcflac`, `qmcogg`, `mflac`, `mgg`, `mmp4`, `kgm`, `kgma`, `vpr`, `tm0`, `tm2`, `tm3`, `tm6`, `kwm`
     - 非音频附属/临时文件（`.lrc`、`.jpg`、`.tmp` 等）扫描时直接忽略。

---

### 阶段 1：最小可用播放器（MVP）

按依赖顺序拆分为 6 个里程碑，每个里程碑均可独立验证。

#### M1.1 工程骨架与数据库层
- [x] 创建 macOS SwiftUI 应用工程，接入 GRDB（SPM）。
- [x] 实现 `DatabaseManager`（WAL 模式、外键开启、`Migration v1`）。
- [x] 实现 `ScanRootRepository`、`TrackRepository`、`AudioFileRepository` 与基础单元测试。
- **完成标准**：应用启动后自动在 Application Support 创建数据库，所有 Repository 单测通过。

#### M1.2 目录扫描、元数据提取与封面缓存
- [x] 定义 `MetadataReader` 协议及具体实现（按阶段 0 决策选 `AVFoundation` 或专用库）。
- [x] 实现文件分类器：区分可解码音频、已知平台加密格式、未知/损坏文件。
- [x] 实现 `LibraryScanner`：递归扫描 + 有界并发读取 + 批量事务入库 + 进度回调（已发现/已处理/异常数）。
- [x] 实现 `ArtworkCache`：优先提取内嵌图，其次同目录 `cover.jpg`/`folder.jpg`/`album.png`；计算哈希去重并生成缩略图（如 160×160）存入缓存目录。
- [x] 实现目录设置页：通过 `NSOpenPanel` 添加/移除目录，触发首次扫描并展示进度。
- **完成标准**：导入真实个人目录，全量入库无崩溃，同专辑歌曲共享同一封面缓存文件。

#### M1.3 歌曲列表、中文检索与异常文件视图
- [x] 实现 `TextNormalizer`：统一小写、全角转半角、繁体转简体（基于 `CFStringTransform` 或内置映射），入库时写入 `tracks.search_text`。
- [x] 定义列表轻量行模型 `TrackRow`（仅包含列表必需字段），查询全量/筛选结果并支持基础排序（标题、艺术家、专辑、时长、添加时间）。
- [x] 实现侧边栏最小导航：`所有歌曲`、`异常/未支持文件`、`设置`。
- [x] 实现主区域歌曲列表（SwiftUI `Table`），顶部带实时搜索框（支持 1–2 字中文及繁简输入，防抖 100ms）。
- [x] 实现 `异常/未支持文件` 视图：展示文件状态、原因与“在 Finder 中显示”按钮。
- **完成标准**：万级曲库下滚动与搜索流畅；加密或损坏文件不出现在“所有歌曲”中且可一键在 Finder 定位。

#### M1.4 播放引擎与播放控制器
- [x] 实现 `AudioEngine`（独立串行队列封装 `AVAudioEngine` + `AVAudioPlayerNode`）：
  - 支持 `load` / `play` / `pause` / `seek` / `setVolume`。
  - 每次调度分配递增 `scheduleToken`，丢弃过期完成回调。
  - 根据曲目格式动态重连或匹配输出格式，兼容不同采样率与声道数。
  - 监听 `AVAudioEngineConfigurationChange`，设备切换后自动重建引擎并从当前位置恢复。
  - VBR MP3 Seek 做帧边界保护（接近结尾直接触发自然结束）。
- [x] 实现 `PlaybackController`：管理播放状态机、250ms 进度轮询、自动下一首。
- **完成标准**：支持 MP3/FLAC/M4A/WAV 连续播放、快速切歌、频繁拖动进度条、切换音频输出设备均无崩溃或错乱。

#### M1.5 播放队列与底部播放栏
- [x] 实现 `QueueManager`：维护播放队列（允许重复曲目）、当前索引、播放模式（顺序/随机/列表循环/单曲循环），并支持“从当前列表播放全部”。
- [x] 实现底部播放栏：当前封面、标题/艺术家、播放/暂停/上/下一首、可拖动进度条、音量滑块、播放模式切换、队列弹窗入口。
- [x] 队列弹窗支持查看当前队列、点击跳转、移除单曲与清空队列。
- **完成标准**：完整的“选目录 → 扫描 → 搜索 → 点击播放 → 切歌/拖动/改模式”闭环跑通。

#### M1.6 阶段 1 真机验收与性能摸底
- [x] 记录实测数据（Debug 构建基线）：
  - 真实曲库 `/Users/lhqs/Music/网易云音乐` 全量扫描入库 + 封面缩略图生成：`4.75s`（入库 `244` 首、隔离 `.ncm` `294` 个、封面去重为 `99` 张）。
  - 万级曲库冷启动打开 SQLite + 拉取 10,000 条 `TrackRow`：`368.80 ms`（目标 `< 500 ms`）。
  - 万级曲库 2 字中文检索 `'晴天'`：`8.76 ms`；繁体检索 `'葉惠美'`：`8.15 ms`（目标 `< 50 ms`）。
- [ ] 使用个人真实曲库启动 GUI 跑完第 4 节的交互验收清单（大列表滚动帧率、物理设备热切换）。

---

### 阶段 2：完整音乐库（概览）

在阶段 1 验收通过后启动，按以下顺序推进：

1. **分组浏览视图**：专辑视图（按 `album_artist` + `album` 归组）、艺术家视图、文件夹树视图。
2. **增量扫描与目录监听**：启动时按 `size + modified_at + file_resource_id` 增量核对；接入 `FSEvents` 合并目录事件触发局部重扫；处理外置磁盘离线与缺失文件标记。
3. **播放列表与播放历史**：新增 Migration v2（`playlists`、`playlist_items`、`play_history`），支持创建/编辑播放列表与最近播放记录。
4. **状态恢复与中文增强**：重启恢复队列、随机顺序和播放进度；补充中文拼音排序与首字母搜索。

### 阶段 3 & 4：体验打磨与高级管理（概览）

- **阶段 3**：无缝播放（Gapless 双缓冲/预调度）、淡入淡出、`MPRemoteCommandCenter` 与 `MPNowPlayingInfoCenter` 系统媒体控制、应用快捷键、歌词展示（内嵌/同目录 `.lrc`）、ReplayGain。
- **阶段 4**：激活 `tracks` 1:N `audio_files` 多音源关联、内容指纹去重、CUE/额外格式解码（FFmpeg/独立解码器评估）、标签编辑、M3U/M3U8 导入导出。

---

## 4. 阶段 1 验收清单（QA Checklist）

| 验收项 | 操作场景 | 通过标准 |
| --- | --- | --- |
| 首次扫描 | 导入真实个人收藏目录 | 不崩溃、界面可正常交互、进度实时更新、入库数量与预期一致 |
| 边扫边播 | 后台全量扫描时播放无损 FLAC | 音频播放连续，无明显爆音或持续卡顿 |
| 冷启动 | 退出后重新打开应用（万级曲库） | 500ms 内展示已有歌曲列表 |
| 中文检索 | 搜索 1–2 字歌名、繁简体混输、艺术家/专辑名 | 响应 < 50ms，结果准确 |
| 格式与异常隔离 | 目录中混入 `.ncm`/`.qmc*` 与 0 字节损坏 MP3 | 不污染主列表，可在异常视图查看原因并在 Finder 定位 |
| 播放边界 | 快速连点下一首 10 次、拖动进度到最后 1 秒 | 无状态错乱、无旧回调误触发切歌、无崩溃 |
| 设备热切换 | 播放中连接/断开蓝牙耳机或切换系统输出设备 | 自动恢复播放（或清晰保持暂停态），不出现无声卡死 |
| 跨采样率切歌 | 44.1kHz MP3 与 96kHz FLAC 交替播放 | 音高、语速正常，无杂音或引擎报错 |
| 大列表滚动 | 1 万首以上曲库快速上下拖动滚动条 | 视觉流畅、内存占用平稳，无明显封面闪烁错位 |

---

## 5. 下一步启动动作

建议立即执行 **阶段 0（T0.1–T0.4）**：先创建 `Tools/SpikeCLI`，用你本地的真实音乐文件夹跑出样本分析报告，确认标签库选型与音频引擎边界后，再正式创建 macOS App 工程进入 M1.1。
