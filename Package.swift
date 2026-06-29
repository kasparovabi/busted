// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Busted",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "BustedCore"),
        .executableTarget(
            name: "BustedApp",
            dependencies: ["BustedCore"]
        ),
        .testTarget(
            name: "BustedCoreTests",
            dependencies: ["BustedCore"]
        ),
    ]
)
