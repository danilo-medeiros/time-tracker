// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "TimeTrackerMCP",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(name: "TimeTracker", path: ".."),
        // Upstream PR #276 accepts structured initialize capabilities on macOS 13.
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git",
                 revision: "6f02d8e7b5c0795698f5a90366f2081ebc91530d")
    ],
    targets: [
        .executableTarget(name: "TimeTrackerMCP", dependencies: [
            .product(name: "TimeTrackerCore", package: "TimeTracker"),
            .product(name: "MCP", package: "swift-sdk")
        ])
    ]
)
