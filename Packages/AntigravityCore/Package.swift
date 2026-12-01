// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AntigravityCore",
    platforms: [
        .macOS(.v14),
        .iOS(.v17),
        .macCatalyst(.v17)
    ],
    products: [
        .library(
            name: "AntigravityCore",
            targets: ["AntigravityCore"]
        )
    ],
    targets: [
        .target(
            name: "AntigravityCore",
            dependencies: [],
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("Security"),
                .linkedFramework("Network")
            ]
        ),
        .testTarget(
            name: "AntigravityCoreTests",
            dependencies: ["AntigravityCore"]
        )
    ]
)
