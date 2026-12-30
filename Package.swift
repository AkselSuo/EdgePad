// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EdgePad",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Exact on purpose: this is the code that installs updates. Older versions have a security hole
        // in apps without a paid Apple certificate (GHSA-x8vx-9cjg-vr2f).
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.2"),
    ],
    targets: [
        .target(name: "EdgePadCore"),
        .executableTarget(name: "EdgePad", dependencies: ["EdgePadCore", .product(name: "Sparkle", package: "Sparkle")]),
        .testTarget(name: "EdgePadCoreTests", dependencies: ["EdgePadCore"]),
    ],
    swiftLanguageModes: [.v5]
)
