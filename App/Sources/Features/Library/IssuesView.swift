import AppKit
import Core
import SwiftUI

public struct IssuesView: View {
    @Bindable var store: LibraryStore

    public init(store: LibraryStore) {
        self.store = store
    }

    public var body: some View {
        Group {
            if store.issueRows.isEmpty && store.isSecondaryLoading {
                IssuesTableSkeletonView()
            } else if store.issueRows.isEmpty {
                ContentUnavailableView(
                    "没有异常或未支持的文件",
                    systemImage: "checkmark.circle",
                    description: Text("所有已扫描音频文件均可正常识别。")
                )
            } else {
                Table(store.issueRows) {
                    TableColumn("文件名") { row in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.fileName)
                                .lineLimit(1)
                            Text(row.relativePath)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    .width(min: 200, ideal: 280)

                    TableColumn("状态") { row in
                        statusBadge(row.status)
                    }
                    .width(90)

                    TableColumn("格式") { row in
                        Text(row.fileExtension.uppercased())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .width(64)

                    TableColumn("原因") { row in
                        Text(row.errorMessage ?? "未知异常")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .width(min: 180, ideal: 240)

                    TableColumn("操作") { row in
                        Button("在 Finder 中显示") {
                            let url = URL(fileURLWithPath: row.fullPath)
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                        .buttonStyle(.link)
                    }
                    .width(120)
                }
            }
        }
        .navigationTitle("异常 / 未支持文件 (\(store.issueRows.count))")
    }

    private func statusBadge(_ status: AudioFileStatus) -> some View {
        let (label, color): (String, Color) = switch status {
        case .unsupported: ("不支持", .orange)
        case .corrupted: ("损坏", .red)
        case .missing: ("缺失", .secondary)
        case .ok: ("正常", .green)
        }
        return Text(label)
            .font(.caption)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}
