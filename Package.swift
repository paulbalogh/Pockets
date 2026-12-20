// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Pockets",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Pockets",
            path: "Sources/Pockets",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
