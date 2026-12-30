// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "CatchMoonDesktop",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "CatchMoonCore",
            targets: ["CatchMoonCore"]
        ),
        .executable(
            name: "CatchMoonApp",
            targets: ["CatchMoonApp"]
        )
    ],
    targets: [
        .target(
            name: "CatchMoonCore",
            path: "Sources/CatchMoonCore"
        ),
        .executableTarget(
            name: "CatchMoonApp",
            dependencies: ["CatchMoonCore"],
            path: "Sources/CatchMoonApp"
        ),
        .testTarget(
            name: "CatchMoonCoreTests",
            dependencies: ["CatchMoonCore"],
            path: "Tests/CatchMoonCoreTests"
        )
    ]
)
