// swift-tools-version: 6.0
import PackageDescription

#if os(macOS)
let excluded: [String] = []
#else
let excluded = ["App.swift", "Dashboard.swift", "MacDevices.swift", "MacWatcher.swift", "Session.swift"]
#endif

let package = Package(name: "Pairtrail", platforms: [.macOS(.v14)], targets: [
    .target(name: "TraceKit"),
    .testTarget(name: "TraceKitTests", dependencies: ["TraceKit"]),
    .executableTarget(name: "Pairtrail", dependencies: ["TraceKit"], exclude: excluded),
])
