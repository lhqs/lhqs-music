import AppKit
import Core
import SwiftUI

public struct SettingsView: View {
    @Bindable var store: LibraryStore
    @Bindable var coordinator: PlayerCoordinator
    @State private var dedupeMessage: String?
    @AppStorage("mainAppSkin") private var skinRaw: String = MainAppSkin.system.rawValue

    public init(store: LibraryStore, coordinator: PlayerCoordinator) {
        self.store = store
        self.coordinator = coordinator
    }

    public var body: some View {
        Form {
            Section("音乐库统计") {
                LabeledContent("已入库歌曲", value: "\(store.trackCount) 首")
                LabeledContent("异常 / 未支持文件", value: "\(store.issueCount) 个")
            }

            Section("界面外观") {
                Picker("主页皮肤", selection: $skinRaw) {
                    ForEach(MainAppSkin.allCases) { skin in
                        Text(skin.rawValue).tag(skin.rawValue)
                    }
                }
            }

            Section("播放体验") {
                Toggle("无缝播放 (Gapless)", isOn: Binding(
                    get: { coordinator.playback.isGaplessEnabled },
                    set: {
                        coordinator.playback.isGaplessEnabled = $0
                        coordinator.playback.preScheduleNextTrack($0 ? coordinator.queue.peekNextTrack(isAutoAdvance: true) : nil)
                    }
                ))
                Toggle("平滑淡入 (Fade-In)", isOn: Binding(
                    get: { coordinator.playback.isFadeEnabled },
                    set: { coordinator.playback.isFadeEnabled = $0 }
                ))
                Toggle("ReplayGain 响度均衡", isOn: Binding(
                    get: { coordinator.playback.isReplayGainEnabled },
                    set: { coordinator.playback.isReplayGainEnabled = $0 }
                ))
            }

            Section {
                if store.scanRoots.isEmpty {
                    Text("尚未添加音乐目录，点击下方按钮选择本地文件夹。")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.scanRoots) { root in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(root.path)
                                    .font(.body)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                HStack(spacing: 12) {
                                    Text("状态: \(statusLabel(root.status))")
                                    if let lastScanned = root.lastScannedAt {
                                        Text("上次扫描: \(lastScanned.formatted(date: .abbreviated, time: .shortened))")
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Button("扫描") {
                                store.scanSingle(root)
                            }
                            .disabled(store.isScanning)

                            Button("移除", role: .destructive) {
                                store.removeRoot(root)
                            }
                            .disabled(store.isScanning)
                        }
                        .padding(.vertical, 4)
                    }
                }

                HStack {
                    Button("添加音乐目录…") {
                        pickDirectories()
                    }
                    .disabled(store.isScanning)

                    Button("重新扫描全部") {
                        store.rescanAll()
                    }
                    .disabled(store.isScanning || store.scanRoots.isEmpty)
                }
            } header: {
                Text("音乐目录")
            }

            if let progress = store.scanProgress {
                Section("扫描进度") {
                    VStack(alignment: .leading, spacing: 8) {
                        if progress.discoveredCount > 0 {
                            ProgressView(
                                value: Double(progress.processedCount),
                                total: Double(max(progress.discoveredCount, 1))
                            )
                        } else if store.isScanning {
                            ProgressView()
                        }
                        HStack {
                            Text(store.isScanning ? "正在扫描: \(progress.currentRootPath)" : "扫描完成")
                                .font(.caption)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text("已处理 \(progress.processedCount)/\(progress.discoveredCount) · 新增/更新 \(progress.importedCount) · 跳过未变更 \(progress.unchangedCount) · 异常 \(progress.issueCount)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("曲库整理与多音源合并") {
                HStack {
                    Button("检测并合并重复曲目") {
                        let result = store.mergeAllDuplicates()
                        if result.groupsMerged == 0 {
                            dedupeMessage = "未发现重复曲目。"
                        } else {
                            dedupeMessage = "已合并 \(result.groupsMerged) 组重复曲目，关联 \(result.tracksRemoved) 个多音源。"
                        }
                    }
                    if let dedupeMessage {
                        Text(dedupeMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let error = store.lastError {
                Section("错误") {
                    Text(error)
                        .foregroundStyle(.red)
                        .font(.caption)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("设置")
    }

    private func pickDirectories() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "选择音乐目录"
        if panel.runModal() == .OK {
            store.addDirectories(panel.urls)
        }
    }

    private func statusLabel(_ status: ScanRootStatus) -> String {
        switch status {
        case .available: "可用"
        case .offline: "离线"
        case .unauthorized: "未授权"
        }
    }
}
