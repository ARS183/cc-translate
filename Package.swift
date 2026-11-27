// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CCTranslate",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure translation logic (no AppKit) so it can be unit-tested.
        .target(name: "CCTranslateCore"),
        // The menu-bar app.
        .executableTarget(name: "CCTranslate", dependencies: ["CCTranslateCore"]),
        .testTarget(name: "CCTranslateTests", dependencies: ["CCTranslateCore"]),
    ]
)
