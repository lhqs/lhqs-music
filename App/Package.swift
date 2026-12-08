// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "lhqs-music",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "lhqs-music", targets: ["LhqMusicApp"]),
        .library(name: "Core", targets: ["Core"]),
        .library(name: "Features", targets: ["Features"])
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0")
    ],
    targets: [
        .target(
            name: "Core",
            dependencies: [
                .product(name: "GRDB", package: "GRDB.swift")
            ],
            path: "Sources/Core"
        ),
        .target(
            name: "Features",
            dependencies: ["Core"],
            path: "Sources/Features"
        ),
        .executableTarget(
            name: "LhqMusicApp",
            dependencies: ["Core", "Features"],
            path: "Sources/App"
        ),
        .testTarget(
            name: "CoreTests",
            dependencies: ["Core"],
            path: "Tests/CoreTests"
        )
    ]
)
