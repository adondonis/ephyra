// swift-tools-version: 6.2
// Lets xtool build the app on Linux. CI builds the same sources with Xcode through project.yml.
import PackageDescription

/// The first version is the oldest iOS that the app runs on, the second the SDK. On Linux, the build would name the first
/// one for both, and newer versions of iOS would show the app as if made for that.
let platformVersion = LinkerSetting.unsafeFlags([
    "-Xlinker", "-platform_version", "-Xlinker", "ios", "-Xlinker", "26.0", "-Xlinker", "27.1",
])

let package = Package(
    name: "Ephyra",
    platforms: [.iOS(.v26)],
    products: [
        .library(name: "Ephyra", targets: ["Ephyra"]),
        .library(name: "EphyraWidgets", targets: ["EphyraWidgets"]),
    ],
    dependencies: [
        .package(path: "EphyraKit"),
    ],
    targets: [
        .target(
            name: "Ephyra",
            dependencies: [
                .product(name: "EphyraCore", package: "EphyraKit"),
                .product(name: "EphyraPlatform", package: "EphyraKit"),
            ],
            path: "App",
            exclude: ["Info.plist", "Ephyra.entitlements"],
            linkerSettings: [platformVersion]
        ),
        .target(
            name: "EphyraWidgets",
            dependencies: [.product(name: "EphyraCore", package: "EphyraKit")],
            path: "Widgets",
            exclude: ["Info.plist"],
            linkerSettings: [
                platformVersion,
                // Without this, xtool makes an empty extension: https://github.com/xtool-org/xtool/issues/313
                .unsafeFlags(["-Xlinker", "-u", "-Xlinker", "_main"]),
            ]
        ),
    ]
)
