// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Unlagged",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "Unlagged", targets: ["Unlagged"]),
        .executable(name: "unlagged-cli", targets: ["UnlaggedCLI"]),
        .library(name: "UnlaggedCore", targets: ["UnlaggedCore"]),
    ],
    targets: [
        .target(name: "UnlaggedCore"),
        .executableTarget(name: "Unlagged", dependencies: ["UnlaggedCore"]),
        .executableTarget(name: "UnlaggedCLI", dependencies: ["UnlaggedCore"]),
        .testTarget(name: "UnlaggedCoreTests", dependencies: ["UnlaggedCore"]),
    ]
)
