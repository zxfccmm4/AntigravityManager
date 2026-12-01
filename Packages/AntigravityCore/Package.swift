// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AntigravityCore",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .library(
            name: "AntigravityCore",
            targets: ["AntigravityCore"]
        ),
        .library(
            name: "AntigravityDomain",
            targets: ["AntigravityDomain"]
        ),
        .library(
            name: "AntigravityInfra",
            targets: ["AntigravityInfra"]
        )
    ],
    targets: [
        .target(
            name: "AntigravityDomain",
            dependencies: [],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .target(
            name: "AntigravityInfra",
            dependencies: ["AntigravityDomain"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("Network"),
                .linkedFramework("AppKit")
            ]
        ),
        .target(
            name: "AntigravityCore",
            dependencies: ["AntigravityDomain", "AntigravityInfra"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "AntigravityCoreTests",
            dependencies: ["AntigravityCore", "AntigravityDomain", "AntigravityInfra"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
