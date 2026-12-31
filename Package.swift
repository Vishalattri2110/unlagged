// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Unlagged",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "UnlaggedCore"),
        .executableTarget(name: "Unlagged", dependencies: ["UnlaggedCore"]),
        .testTarget(name: "UnlaggedCoreTests", dependencies: ["UnlaggedCore"]),
    ]
)
