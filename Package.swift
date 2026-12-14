// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "NotchVoice",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "NotchVoice",
            path: "Sources/NotchVoice",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
