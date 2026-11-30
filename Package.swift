// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "MapleEXP",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "MapleEXP", path: "Sources/MapleEXP"),
    ],
    swiftLanguageModes: [.v5]
)
