// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CCTranslate",
    platforms: [.macOS("26.0")],  // Apple on-device translation API
    targets: [
        // Pure translation logic (no AppKit) so it can be unit-tested.
        .target(name: "CCTranslateCore"),
        // The menu-bar app.
        .executableTarget(name: "CCTranslate", dependencies: ["CCTranslateCore"]),
        .testTarget(name: "CCTranslateTests", dependencies: ["CCTranslateCore"]),
    ]
)
