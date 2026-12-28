// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "EphyraKit",
    platforms: [.iOS(.v26)],
    products: [
        .library(name: "EphyraCore", targets: ["EphyraCore"]),
        .library(name: "EphyraPlatform", targets: ["EphyraPlatform"]),
    ],
    targets: [
        .target(name: "EphyraCore"),
        // Every file here is wrapped in `#if os(iOS)`, so `swift test` still works on Linux.
        .target(name: "EphyraPlatform", dependencies: ["EphyraCore"]),
        .testTarget(name: "EphyraCoreTests", dependencies: ["EphyraCore"]),
    ]
)
