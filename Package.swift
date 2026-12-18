// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "MacMonitor",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "MacMonitor", targets: ["MacMonitor"])],
    targets: [
        .target(name: "Probe"),
        .target(name: "MonitorCore", dependencies: ["Probe"]),
        .executableTarget(name: "MacMonitor", dependencies: ["MonitorCore"]),
        .executableTarget(name: "MonitorCheck", dependencies: ["MonitorCore", "Probe"]),
        .testTarget(name: "MonitorCoreTests", dependencies: ["MonitorCore"]),
    ],
    swiftLanguageModes: [.v5]
)
