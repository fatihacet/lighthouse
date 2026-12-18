// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Lighthouse",
    platforms: [.macOS(.v14)],
    targets: [
        // Config, search, storage and the built-in extensions. No AppKit, covered by unit tests.
        .target(
            name: "LighthouseCore",
            path: "Sources/LighthouseCore",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .executableTarget(
            name: "Lighthouse",
            dependencies: ["LighthouseCore"],
            path: "Sources/Lighthouse",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(
            name: "LighthouseCoreTests",
            dependencies: ["LighthouseCore"],
            path: "Tests/LighthouseCoreTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
