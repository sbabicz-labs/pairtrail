// swift-tools-version: 6.0
import PackageDescription

var targets: [Target] = [
    .target(name: "TraceKit"),
    .testTarget(name: "TraceKitTests", dependencies: ["TraceKit"]),
]
#if os(macOS)
targets.append(.executableTarget(name: "Pairtrail", dependencies: ["TraceKit"]))
#endif

let package = Package(name: "Pairtrail", platforms: [.macOS(.v14)], targets: targets)
