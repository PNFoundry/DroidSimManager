// swift-tools-version: 5.10
import PackageDescription
let package = Package(
    name: "DroidSimManager", platforms: [.macOS(.v14)],
    targets: [
        .target(name: "Core"),
        .executableTarget(name: "DroidSimMCP", dependencies: ["Core"]),
        .executableTarget(name: "Manager", dependencies: ["Core"]),
        .testTarget(name: "CoreTests", dependencies: ["Core"])
    ]
)
