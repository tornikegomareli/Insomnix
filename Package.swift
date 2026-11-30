// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Veil",
    platforms: [
        .macOS(.v26),
    ],
    targets: [
        .executableTarget(
            name: "Veil",
            path: "Sources/Veil",
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ])
    ]
)
