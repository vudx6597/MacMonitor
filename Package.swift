// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "BoltScope",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "BoltScope", targets: ["BoltScope"])],
    targets: [
        .target(name: "Probe"),
        .target(name: "MonitorCore", dependencies: ["Probe"]),
        .executableTarget(name: "BoltScope", dependencies: ["MonitorCore"]),
        .executableTarget(name: "Bench", dependencies: ["MonitorCore"]),
        .executableTarget(name: "MonitorCheck", dependencies: ["MonitorCore", "Probe"]),
        .testTarget(name: "MonitorCoreTests", dependencies: ["MonitorCore"]),
    ],
    swiftLanguageModes: [.v5]
)
