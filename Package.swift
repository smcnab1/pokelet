// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "PokeletCore",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "PokeletCore",
            path: "Pokelet",
            exclude: ["App", "Assets.xcassets", "Info.plist", "Resources", "Views",
                      "Cursor/CursorOverlayWindow.swift", "Services/CursorController.swift",
                      "Services/HotKeys.swift", "Services/PresentationTap.swift"],
            sources: ["Models", "Cursor", "Services/SoundPlayer.swift", "Services/InteractiveClickSound.swift",
                      "Services/UsageAnalytics.swift"]
        ),
        .testTarget(name: "PokeletCoreTests", dependencies: ["PokeletCore"])
    ]
)
