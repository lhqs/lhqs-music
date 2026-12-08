// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SpikeCLI",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "spike-cli", targets: ["SpikeCLI"])
    ],
    targets: [
        .executableTarget(
            name: "SpikeCLI",
            path: "Sources/SpikeCLI"
        )
    ]
)
