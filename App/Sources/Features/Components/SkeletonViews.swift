import SwiftUI

/// Lightweight GPU-composited pulse animation container for skeleton screens.
/// Animates a single opacity property at the container level to avoid per-shape layout or timer overhead.
public struct SkeletonContainer<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false
    private let content: () -> Content

    public init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    public var body: some View {
        content()
            .opacity(reduceMotion ? 0.65 : (isPulsing ? 0.38 : 0.85))
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                    isPulsing = true
                }
            }
    }
}

public struct SkeletonBlock: View {
    let width: CGFloat?
    let height: CGFloat
    var cornerRadius: CGFloat = 5

    public init(width: CGFloat? = nil, height: CGFloat, cornerRadius: CGFloat = 5) {
        self.width = width
        self.height = height
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.primary.opacity(0.09))
            .frame(width: width, height: height)
    }
}

/// Skeleton matching `LibraryView`'s `Table` layout (cover, title, artist, album, format, duration, actions).
public struct TrackTableSkeletonView: View {
    private let rowCount: Int

    private static let titleWidths: [CGFloat] = [140, 185, 120, 165, 200, 130, 155, 175]
    private static let artistWidths: [CGFloat] = [90, 115, 80, 130, 95, 105, 85, 120]
    private static let albumWidths: [CGFloat] = [125, 95, 145, 110, 135, 100, 150, 115]

    public init(rowCount: Int = 14) {
        self.rowCount = rowCount
    }

    public var body: some View {
        SkeletonContainer {
            VStack(spacing: 0) {
                // Table header bar
                HStack(spacing: 16) {
                    SkeletonBlock(width: 44, height: 10, cornerRadius: 3)
                        .frame(minWidth: 180, idealWidth: 280, maxWidth: .infinity, alignment: .leading)
                    SkeletonBlock(width: 44, height: 10, cornerRadius: 3)
                        .frame(minWidth: 120, idealWidth: 180, maxWidth: 220, alignment: .leading)
                    SkeletonBlock(width: 36, height: 10, cornerRadius: 3)
                        .frame(minWidth: 120, idealWidth: 200, maxWidth: 240, alignment: .leading)
                    SkeletonBlock(width: 30, height: 10, cornerRadius: 3)
                        .frame(width: 64, alignment: .leading)
                    SkeletonBlock(width: 30, height: 10, cornerRadius: 3)
                        .frame(width: 56, alignment: .leading)
                    SkeletonBlock(width: 30, height: 10, cornerRadius: 3)
                        .frame(width: 82, alignment: .leading)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(Color.primary.opacity(0.025))

                Divider()

                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(0..<rowCount, id: \.self) { index in
                            HStack(spacing: 16) {
                                HStack(spacing: 10) {
                                    SkeletonBlock(width: 30, height: 30, cornerRadius: 6)
                                    SkeletonBlock(
                                        width: Self.titleWidths[index % Self.titleWidths.count],
                                        height: 12,
                                        cornerRadius: 4
                                    )
                                }
                                .frame(minWidth: 180, idealWidth: 280, maxWidth: .infinity, alignment: .leading)

                                SkeletonBlock(
                                    width: Self.artistWidths[index % Self.artistWidths.count],
                                    height: 11,
                                    cornerRadius: 4
                                )
                                .frame(minWidth: 120, idealWidth: 180, maxWidth: 220, alignment: .leading)

                                SkeletonBlock(
                                    width: Self.albumWidths[index % Self.albumWidths.count],
                                    height: 11,
                                    cornerRadius: 4
                                )
                                .frame(minWidth: 120, idealWidth: 200, maxWidth: 240, alignment: .leading)

                                SkeletonBlock(width: 40, height: 18, cornerRadius: 9)
                                    .frame(width: 64, alignment: .leading)

                                SkeletonBlock(width: 36, height: 11, cornerRadius: 4)
                                    .frame(width: 56, alignment: .leading)

                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(Color.primary.opacity(0.09))
                                        .frame(width: 22, height: 22)
                                    Circle()
                                        .fill(Color.primary.opacity(0.07))
                                        .frame(width: 22, height: 22)
                                    Circle()
                                        .fill(Color.primary.opacity(0.07))
                                        .frame(width: 22, height: 22)
                                }
                                .frame(width: 82, alignment: .leading)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 7)
                            .background(index.isMultiple(of: 2) ? Color.clear : Color.primary.opacity(0.015))
                        }
                    }
                }
                .scrollDisabled(true)
            }
        }
        .accessibilityLabel("正在加载歌曲列表")
    }
}

/// Skeleton matching `AlbumsView`'s adaptive card grid.
public struct AlbumsGridSkeletonView: View {
    private let itemCount: Int
    private let columns = [
        GridItem(.adaptive(minimum: 160, maximum: 200), spacing: 20)
    ]

    public init(itemCount: Int = 12) {
        self.itemCount = itemCount
    }

    public var body: some View {
        SkeletonContainer {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 22) {
                    ForEach(0..<itemCount, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 8) {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.primary.opacity(0.09))
                                .aspectRatio(1, contentMode: .fit)
                            SkeletonBlock(width: index.isMultiple(of: 2) ? 130 : 105, height: 12, cornerRadius: 4)
                            SkeletonBlock(width: index.isMultiple(of: 3) ? 95 : 75, height: 10, cornerRadius: 4)
                        }
                    }
                }
                .padding(22)
            }
            .scrollDisabled(true)
        }
        .accessibilityLabel("正在加载专辑")
    }
}

/// Skeleton matching `ArtistsView` / `FoldersView` / `PlaylistsView` split-view layout.
public struct SplitListSkeletonView: View {
    private let showAvatar: Bool
    private let rowCount: Int

    public init(showAvatar: Bool = true, rowCount: Int = 10) {
        self.showAvatar = showAvatar
        self.rowCount = rowCount
    }

    public var body: some View {
        SkeletonContainer {
            HSplitView {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(0..<rowCount, id: \.self) { index in
                            HStack(spacing: 10) {
                                if showAvatar {
                                    SkeletonBlock(width: 32, height: 32, cornerRadius: 6)
                                } else {
                                    SkeletonBlock(width: 20, height: 16, cornerRadius: 4)
                                }
                                VStack(alignment: .leading, spacing: 5) {
                                    SkeletonBlock(width: index.isMultiple(of: 2) ? 120 : 95, height: 11, cornerRadius: 4)
                                    if showAvatar {
                                        SkeletonBlock(width: 80, height: 9, cornerRadius: 3)
                                    }
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                        }
                    }
                    .padding(.vertical, 8)
                }
                .scrollDisabled(true)
                .frame(minWidth: 220, idealWidth: 260, maxWidth: 340, maxHeight: .infinity)

                VStack(spacing: 0) {
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            SkeletonBlock(width: 140, height: 18, cornerRadius: 5)
                            SkeletonBlock(width: 90, height: 11, cornerRadius: 4)
                        }
                        Spacer()
                        SkeletonBlock(width: 78, height: 26, cornerRadius: 6)
                    }
                    .padding()

                    Divider()

                    TrackListSkeletonView(rowCount: 8)
                }
                .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityLabel("正在加载列表")
    }
}

/// Skeleton matching `TrackListRow` lists (`RecentPlaysView`, detail panes).
public struct TrackListSkeletonView: View {
    private let rowCount: Int
    private static let titleWidths: [CGFloat] = [150, 195, 130, 175, 160, 140]

    public init(rowCount: Int = 10) {
        self.rowCount = rowCount
    }

    public var body: some View {
        SkeletonContainer {
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(0..<rowCount, id: \.self) { index in
                        HStack(spacing: 12) {
                            SkeletonBlock(width: 34, height: 34, cornerRadius: 6)
                            VStack(alignment: .leading, spacing: 5) {
                                SkeletonBlock(
                                    width: Self.titleWidths[index % Self.titleWidths.count],
                                    height: 12,
                                    cornerRadius: 4
                                )
                                SkeletonBlock(width: 110, height: 10, cornerRadius: 3)
                            }
                            Spacer()
                            SkeletonBlock(width: 70, height: 10, cornerRadius: 3)
                            SkeletonBlock(width: 36, height: 10, cornerRadius: 3)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                    }
                }
                .padding(10)
            }
            .scrollDisabled(true)
        }
        .accessibilityLabel("正在加载曲目列表")
    }
}

/// Skeleton matching `IssuesView`'s table layout.
public struct IssuesTableSkeletonView: View {
    private let rowCount: Int

    public init(rowCount: Int = 10) {
        self.rowCount = rowCount
    }

    public var body: some View {
        SkeletonContainer {
            VStack(spacing: 0) {
                HStack(spacing: 16) {
                    SkeletonBlock(width: 50, height: 10, cornerRadius: 3)
                        .frame(minWidth: 200, idealWidth: 280, maxWidth: .infinity, alignment: .leading)
                    SkeletonBlock(width: 36, height: 10, cornerRadius: 3)
                        .frame(width: 90, alignment: .leading)
                    SkeletonBlock(width: 32, height: 10, cornerRadius: 3)
                        .frame(width: 64, alignment: .leading)
                    SkeletonBlock(width: 40, height: 10, cornerRadius: 3)
                        .frame(minWidth: 160, idealWidth: 240, maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(Color.primary.opacity(0.025))

                Divider()

                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(0..<rowCount, id: \.self) { index in
                            HStack(spacing: 16) {
                                VStack(alignment: .leading, spacing: 4) {
                                    SkeletonBlock(width: index.isMultiple(of: 2) ? 170 : 140, height: 12, cornerRadius: 4)
                                    SkeletonBlock(width: 210, height: 9, cornerRadius: 3)
                                }
                                .frame(minWidth: 200, idealWidth: 280, maxWidth: .infinity, alignment: .leading)

                                SkeletonBlock(width: 60, height: 18, cornerRadius: 9)
                                    .frame(width: 90, alignment: .leading)

                                SkeletonBlock(width: 32, height: 11, cornerRadius: 4)
                                    .frame(width: 64, alignment: .leading)

                                SkeletonBlock(width: 150, height: 11, cornerRadius: 4)
                                    .frame(minWidth: 160, idealWidth: 240, maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                        }
                    }
                }
                .scrollDisabled(true)
            }
        }
        .accessibilityLabel("正在加载异常文件列表")
    }
}
