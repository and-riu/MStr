// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "MStr",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "MStr", path: "Sources/MStr"),
    ],
    swiftLanguageModes: [.v5]
)
