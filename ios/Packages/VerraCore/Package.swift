// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VerraCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "VerraCore",
            targets: ["VerraCore"]
        )
    ],
    targets: [
        .target(
            name: "VerraCore",
            path: "Sources/VerraCore"
        ),
        .testTarget(
            name: "VerraCoreTests",
            dependencies: ["VerraCore"],
            path: "Tests/VerraCoreTests"
        )
    ]
)
