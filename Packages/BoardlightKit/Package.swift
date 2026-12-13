// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "BoardlightKit",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DesignSystem", targets: ["DesignSystem"]),
        .library(name: "Library", targets: ["Library"]),
        .library(name: "Accounts", targets: ["Accounts"]),
        .library(name: "UI", targets: ["UI"]),
        .library(name: "Capture", targets: ["Capture"]),
        .library(name: "EventLog", targets: ["EventLog"]),
        .library(name: "Transcription", targets: ["Transcription"]),
        .library(name: "NotesExport", targets: ["NotesExport"]),
        .library(name: "ReelRenderer", targets: ["ReelRenderer"]),
        .library(name: "ReelPicker", targets: ["ReelPicker"]),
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
            dependencies: ["DesignSystem", "Library", "Accounts", "Capture", "ReelRenderer"]
        ),
        .target(name: "Accounts", dependencies: ["Library"]),
        .testTarget(name: "AccountsTests", dependencies: ["Accounts", "Library"]),
        .target(name: "EventLog"),
        .target(name: "Capture", dependencies: ["EventLog"]),
        .target(name: "Snapshots", dependencies: ["EventLog"]),
        .testTarget(name: "SnapshotsTests", dependencies: ["Snapshots", "EventLog"]),
        .target(name: "Sections", dependencies: ["Library"]),
        .target(name: "NotesExport", dependencies: ["DesignSystem", "EventLog", "Library", "Sections", "Snapshots"]),
        .testTarget(name: "NotesTests", dependencies: ["NotesExport", "Sections", "Snapshots", "Library"]),
        .target(name: "ReelRenderer", dependencies: ["DesignSystem", "EventLog", "Library"]),
        .testTarget(name: "ReelRendererTests", dependencies: ["ReelRenderer", "EventLog", "Library"]),
        .target(name: "ReelPicker", dependencies: ["EventLog", "Library", "ReelRenderer", "Sections"]),
        .testTarget(name: "ReelPickerTests", dependencies: ["ReelPicker", "ReelRenderer", "EventLog", "Library"]),
        .testTarget(name: "EventLogTests", dependencies: ["EventLog"]),
        .testTarget(name: "UITests", dependencies: ["UI", "Library", "Capture", "Accounts"]),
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
