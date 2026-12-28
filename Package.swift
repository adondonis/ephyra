// swift-tools-version: 6.2
// Lets xtool build the app on Linux. CI builds the same sources with Xcode through project.yml.
import PackageDescription

let package = Package(
    name: "Ephyra",
    platforms: [.iOS(.v26)],
    products: [
        .library(name: "Ephyra", targets: ["Ephyra"]),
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
            exclude: ["Info.plist"]
        ),
    ]
)
