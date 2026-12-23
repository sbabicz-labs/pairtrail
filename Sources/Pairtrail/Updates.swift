#if os(macOS)
import CryptoKit
import Foundation

// GitHub's asset service redirects once to a signed HTTPS download.
final class AssetRedirect: NSObject, URLSessionTaskDelegate {
    static func allowed(from origin: URL?, to target: URL?) -> Bool {
        origin?.scheme == "https" && origin?.host == "github.com" && target?.scheme == "https"
            && target?.host == "release-assets.githubusercontent.com"
            && target?.user == nil && target?.password == nil && target?.port == nil
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(Self.allowed(from: response.url, to: request.url) ? request : nil)
    }
}

enum Updates {
    private static var defaults: UserDefaults {
        let identifier = "com.sbabicz-labs.Pairtrail"
        // A CLI symlink can have no main bundle. The app already uses this domain.
        if Bundle.main.bundleIdentifier == identifier { return .standard }
        return UserDefaults(suiteName: identifier) ?? .standard
    }

    private static func fetch(_ address: String, maximum: Int, timeout: TimeInterval) async throws -> Data {
        guard let url = URL(string: address) else { throw CLIError("Invalid GitHub URL.") }
        let config = URLSessionConfiguration.ephemeral
        config.httpAdditionalHeaders = ["User-Agent": "Pairtrail"]
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = timeout
        config.timeoutIntervalForRequest = timeout
        let session = URLSession(configuration: config, delegate: AssetRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let failed = CLIError("GitHub release download failed. Check your network or try again later.")
        do {
            let (stream, response) = try await session.bytes(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  response.expectedContentLength <= maximum else { throw failed }
            var data = Data()
            for try await byte in stream {
                guard data.count < maximum else { throw failed }
                data.append(byte)
            }
            return data
        } catch { throw failed }
    }

    static func latest(timeout: TimeInterval = 10) async throws -> Release {
        let data = try await fetch(Release.endpoint, maximum: 256 * 1024, timeout: timeout)
        return try Release(metadata: data)
    }

    @MainActor static func notice() async -> String? {
        guard ProcessInfo.processInfo.environment["PAIRTRAIL_NO_UPDATE_CHECK"] != "1",
              defaults.object(forKey: "automaticUpdateChecks") as? Bool != false else { return nil }
        let age = Date().timeIntervalSince1970 - defaults.double(forKey: "updateCheckTime")
        if !(0..<86400).contains(age) {
            defaults.set(Date().timeIntervalSince1970, forKey: "updateCheckTime")
            if let release = try? await latest(timeout: 2) {
                defaults.set(release.version, forKey: "latestVersion")
            }
        }
        guard let version = defaults.string(forKey: "latestVersion"), Release.newer(version) else { return nil }
        return version
    }

    static func verify(_ data: Data, for asset: Release.Asset) throws {
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard data.count == asset.size, hash == asset.sha256 else {
            throw CLIError("SHA-256 or size mismatch for \(asset.name). Update stopped.")
        }
    }

    private static func download(_ asset: Release.Asset) async throws -> Data {
        let data = try await fetch(asset.browserDownloadUrl, maximum: asset.size, timeout: 60)
        try verify(data, for: asset)
        return data
    }

    static func run(check: Bool, pin: String?, output: Output) async throws {
        let release = try await latest()
        let available = Release.newer(release.version)
        let install = available && !check
        guard pin == nil || pin?.lowercased() == release.archive.sha256 else {
            throw CLIError("The pinned SHA-256 differs from the latest official release.")
        }
        var message = "No newer release. Running Pairtrail \(Release.current)."
        if install {
            let app = try Installer.runningApp()
            try release.verifyChecksums(await download(release.sums))
            let data = try await download(release.archive)
            try Installer.replace(at: app, with: data, version: release.version)
            message = "Updated to Pairtrail \(release.version). Reopen the app if it is running."
        } else if available {
            message = "Pairtrail \(release.version) available. Run pairtrail update --sha256 \(release.archive.sha256)"
        }
        defaults.set(release.version, forKey: "latestVersion")
        defaults.set(Date().timeIntervalSince1970, forKey: "updateCheckTime")
        try output.send(["type": "update", "current": install ? release.version : Release.current,
                         "latest": release.version, "sha256": release.archive.sha256,
                         "status": install ? "updated" : (available ? "available" : "current")], message)
    }
}
#endif
