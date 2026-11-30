// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Insomnix",
    platforms: [
        .macOS(.v26),
    ],
    targets: [
        .executableTarget(
            name: "Insomnix",
            path: "Sources/Insomnix",
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ])
    ]
)
