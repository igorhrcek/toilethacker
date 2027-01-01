// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ToiletHacker",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "HNCore",
            targets: ["HNCore"]
        ),
        .library(
            name: "HNUI",
            targets: ["HNUI"]
        ),
        .executable(
            name: "ToiletHackerCLI",
            targets: ["ToiletHackerCLI"]
        )
    ],
    targets: [
        .target(
            name: "HNCore",
            dependencies: [],
            path: "Sources/HNCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .target(
            name: "HNUI",
            dependencies: ["HNCore"],
            path: "Sources/HNUI"
        ),
        .executableTarget(
            name: "ToiletHackerCLI",
            dependencies: ["HNCore", "HNUI"],
            path: "Sources/ToiletHackerCLI"
        ),
        .testTarget(
            name: "HNCoreTests",
            dependencies: ["HNCore"],
            path: "Tests/HNCoreTests"
        ),
        .testTarget(
            name: "HNUITests",
            dependencies: ["HNCore", "HNUI"],
            path: "Tests/HNUITests"
        )
    ]
)
