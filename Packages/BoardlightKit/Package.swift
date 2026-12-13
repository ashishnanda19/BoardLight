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
            dependencies: ["DesignSystem", "Library"]
        ),
        .testTarget(name: "DesignSystemTests", dependencies: ["DesignSystem"]),
        .testTarget(name: "LibraryTests", dependencies: ["Library"]),
    ]
)
