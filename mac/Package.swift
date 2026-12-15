// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BlockwiseBar",
    platforms: [.macOS(.v13)],
    targets: [
        // Sign-in, API client, models and time math. No UI.
        .target(name: "BlockwiseCore", path: "Sources/BlockwiseCore"),
        // The menu bar app.
        .executableTarget(name: "BlockwiseBar", dependencies: ["BlockwiseCore"], path: "Sources/BlockwiseBar"),
        // `swift run selfcheck`: checks the core without Xcode's test frameworks.
        .executableTarget(name: "selfcheck", dependencies: ["BlockwiseCore"], path: "Sources/selfcheck"),
    ]
)
