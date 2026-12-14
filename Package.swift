// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TimeTracker",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "TimeTracker", targets: ["TimeTracker"]),
        .library(name: "TimeTrackerCore", targets: ["TimeTrackerCore"])
    ],
    targets: [
        .target(name: "TimeTrackerCore"),
        .executableTarget(name: "TimeTracker", dependencies: ["TimeTrackerCore"]),
        .testTarget(name: "TimeTrackerCoreTests", dependencies: ["TimeTrackerCore"]),
        .testTarget(name: "TimeTrackerTests", dependencies: ["TimeTracker", "TimeTrackerCore"])
    ]
)
