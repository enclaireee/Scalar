// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ScalarCore",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "ScalarCore",
            targets: ["ScalarCore"]
        )
    ],
    targets: [
        .target(
            name: "ScalarCore",
            path: "ScalarCore"
        ),
        .testTarget(
            name: "ScalarCoreTests",
            dependencies: ["ScalarCore"],
            path: "ScalarCoreTests"
        )
    ]
)
