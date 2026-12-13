// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "BoardlightKit",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DesignSystem", targets: ["DesignSystem"]),
        .library(name: "Library", targets: ["Library"]),
        .library(name: "UI", targets: ["UI"]),
        .library(name: "Capture", targets: ["Capture"]),
        .library(name: "EventLog", targets: ["EventLog"]),
        .library(name: "Transcription", targets: ["Transcription"]),
        .executable(name: "boardlight-asr", targets: ["boardlight-asr"]),
    ],
    dependencies: [
        .package(url: "https://github.com/argmaxinc/WhisperKit.git", exact: "1.1.1"),
    ],
    targets: [
        .target(
            name: "DesignSystem",
            resources: [.copy("Resources/Fonts")]
        ),
        .target(
            name: "Library",
            resources: [.process("Resources")]
        ),
        .target(
            name: "UI",
            dependencies: ["DesignSystem", "Library", "Capture"]
        ),
        .target(name: "EventLog"),
        .target(name: "Capture", dependencies: ["EventLog"]),
        .testTarget(name: "EventLogTests", dependencies: ["EventLog"]),
        .testTarget(name: "UITests", dependencies: ["UI", "Library", "Capture"]),
        .testTarget(name: "CaptureTests", dependencies: ["Capture", "EventLog"]),
        .target(
            name: "Transcription",
            dependencies: ["Library", .product(name: "WhisperKit", package: "WhisperKit")]
        ),
        .executableTarget(name: "boardlight-asr", dependencies: ["Transcription"]),
        .testTarget(name: "TranscriptionTests", dependencies: ["Transcription", "Library"]),
        .testTarget(name: "DesignSystemTests", dependencies: ["DesignSystem"]),
        .testTarget(name: "LibraryTests", dependencies: ["Library"]),
    ]
)
