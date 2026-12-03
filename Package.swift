// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "OpenThock",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "OpenThock", targets: ["OpenThock"]),
        .executable(name: "OpenThockChecks", targets: ["OpenThockChecks"]),
        .library(name: "OpenThockCore", targets: ["OpenThockCore"])
    ],
    targets: [
        .target(
            name: "OpenThockCore",
            path: "Sources/OpenThockCore"
        ),
        .target(
            name: "OpenThockPacks",
            dependencies: ["OpenThockCore"],
            path: "Sources/OpenThockPacks"
        ),
        .executableTarget(
            name: "OpenThock",
            dependencies: ["OpenThockCore", "OpenThockPacks"],
            path: "Sources/OpenThock"
        ),
        .executableTarget(
            name: "OpenThockChecks",
            dependencies: ["OpenThockCore", "OpenThockPacks"],
            path: "Sources/OpenThockChecks"
        )
    ]
)
