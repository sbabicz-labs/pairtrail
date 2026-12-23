#if os(macOS)
import Foundation

enum Installer {
    static func runningApp() throws -> URL {
        // Bundle.main can describe the CLI symlink's parent instead of the installed bundle.
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(getpid(), &path, UInt32(path.count)) > 0 else {
            throw CLIError("Could not locate the running Pairtrail executable.")
        }
        let binary = URL(fileURLWithFileSystemRepresentation: path, isDirectory: false, relativeTo: nil)
        let app = binary.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard app.appendingPathComponent("Contents/MacOS/Pairtrail").path == binary.path else {
            throw CLIError("Run update from the installed Pairtrail.app or its CLI link.")
        }
        return app
    }

    private static func run(_ executable: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = ["PATH": "/usr/bin:/bin"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CLIError("Could not unpack or verify the app bundle.") }
    }

    static func validate(_ app: URL, version: String) throws {
        let invalid = CLIError("Expected a signed Pairtrail \(version) app bundle.")
        let info = app.appendingPathComponent("Contents/Info.plist")
        let binary = app.appendingPathComponent("Contents/MacOS/Pairtrail")
        guard app.lastPathComponent == "Pairtrail.app",
              try app.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false,
              try binary.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
              let metadata = try PropertyListSerialization.propertyList(from: Data(contentsOf: info),
                        format: nil) as? [String: Any],
              metadata["CFBundleIdentifier"] as? String == "com.sbabicz-labs.Pairtrail",
              metadata["CFBundleExecutable"] as? String == "Pairtrail",
              metadata["CFBundleShortVersionString"] as? String == version else { throw invalid }
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
    }

    // Both directories must live on the same volume. Never delete the installed app before swapping.
    static func replace(at app: URL, with data: Data, version: String) throws {
        guard geteuid() != 0 else { throw CLIError("Run updates as your normal user, without sudo.") }
        guard Release.newer(version) else { throw CLIError("Refusing to install an older or equal version.") }
        let parent = app.deletingLastPathComponent()
        let stage = parent.appendingPathComponent(".pairtrail-\(UUID().uuidString)", isDirectory: true)
        let files = FileManager.default
        try files.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: stage) }
        let zip = stage.appendingPathComponent("release.zip")
        let next = stage.appendingPathComponent("Pairtrail.app")
        try data.write(to: zip, options: .withoutOverwriting)
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, stage.path])
        try validate(next, version: version)
        try validate(app, version: Release.current)
        guard renamex_np(next.path, app.path, UInt32(RENAME_SWAP)) == 0 else {
            throw CLIError("Could not swap app bundles. Check the install folder permissions and filesystem.")
        }
    }
}
#endif
