// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "CatchMoonIOSCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "CatchMoonIOSCore",
            targets: ["CatchMoonIOSCore"]
        )
    ],
    targets: [
        .target(
            name: "CatchMoonIOSCore",
            path: "Sources/CatchMoonIOSCore"
        ),
        .testTarget(
            name: "CatchMoonIOSCoreTests",
            dependencies: ["CatchMoonIOSCore"],
            path: "Tests/CatchMoonIOSCoreTests"
        )
    ]
)
