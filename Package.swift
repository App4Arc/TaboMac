// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TaboMac",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure logic with no AppKit, so it can be unit tested anywhere.
        .target(name: "TaboCore"),
        .executableTarget(name: "TaboMac", dependencies: ["TaboCore"]),
        .testTarget(name: "TaboCoreTests", dependencies: ["TaboCore"])
    ]
)
