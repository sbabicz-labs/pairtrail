import Foundation
import Testing
@testable import Pairtrail

private let digest = String(repeating: "a", count: 64)
private let name = "Pairtrail-2.10.0-macOS-universal.zip"

private func releaseData(_ overrides: [String: Any] = [:], duplicate: Bool = false) throws -> Data {
    func asset(_ filename: String) -> [String: Any] {
        ["name": filename, "size": 100, "digest": "sha256:" + digest,
         "browser_download_url": "\(Release.repository)/releases/download/v2.10.0/\(filename)"]
    }
    var assets = [asset(name), asset("SHA256SUMS")]
    if duplicate { assets.append(asset(name)) }
    let metadata: [String: Any] = [
        "tag_name": "v2.10.0", "html_url": "\(Release.repository)/releases/tag/v2.10.0",
        "immutable": true, "prerelease": false, "draft": false, "assets": assets
    ]
    return try JSONSerialization.data(withJSONObject: metadata.merging(overrides) { _, new in new })
}

@Test func onlyNewerStableVersionsAreOffered() {
    #expect(Release.newer("2.10.0", than: "2.9.9"))
    #expect(!Release.newer("2.0.0", than: "2.0.0"))
    #expect(!Release.newer("1.99.99", than: "2.0.0"))
    for version in ["", "2", "2.0", "02.0.0", "2.-1.0", "2.0.0-beta", "2.0.0\n", "2.0.0/..", "2.0.0.1"] {
        #expect(!Release.validVersion(version))
    }
}

@Test func onlyOfficialImmutableVersionedAssetsAreAccepted() throws {
    let data = try releaseData()
    let release = try Release(metadata: data)
    #expect(release.version == "2.10.0")
    #expect(release.archive.sha256 == digest)
    for field in ["draft", "prerelease", "immutable"] {
        #expect(throws: CLIError.self) { try Release(metadata: releaseData([field: field != "immutable"])) }
    }
    #expect(throws: CLIError.self) { try Release(metadata: releaseData(duplicate: true)) }
    #expect(throws: CLIError.self) { try Release(metadata: releaseData(["assets": []])) }
    #expect(throws: CLIError.self) { try Release(metadata: releaseData(["tag_name": "v2.0.1"])) }
    let text = try #require(String(data: data, encoding: .utf8))
    for token in ["github.com", "download", "sha256:", "SHA256SUMS", "universal.zip"] {
        let altered = text.replacingOccurrences(of: token, with: token + "other")
        #expect(throws: CLIError.self) { try Release(metadata: Data(altered.utf8)) }
    }
}

@Test func exactlyOneMatchingChecksumIsRequired() throws {
    let release = try Release(metadata: releaseData())
    let line = "\(digest)  \(name)\n"
    #expect(throws: CLIError.self) { try release.verifyChecksums(Data([0xff]) + Data(line.utf8)) }
    try release.verifyChecksums(Data((line + "\(digest)  how-to.mp4\n").utf8))
    for wrong in ["", line + line, "0" + line, line.replacingOccurrences(of: name, with: "another.zip")] {
        #expect(throws: CLIError.self) { try release.verifyChecksums(Data(wrong.utf8)) }
    }
}

#if os(macOS)
@Test func redirectsStayOnGitHubAndRejectForeignOrigins() {
    let origin = URL(string: Release.repository)
    let asset = URL(string: "https://release-assets.githubusercontent.com/path")
    #expect(AssetRedirect.allowed(from: origin, to: asset))
    #expect(!AssetRedirect.allowed(from: URL(string: Release.endpoint), to: asset))
    for host in ["http://release-assets.githubusercontent.com", "https://release-assets.githubusercontent.com.example.org",
                 "https://release-assets.githubusercontent.com:8080", "https://user@release-assets.githubusercontent.com"] {
        #expect(!AssetRedirect.allowed(from: origin, to: URL(string: host)))
    }
}

@Test func exactSizeAndDigestAreCheckedBeforeExtraction() throws {
    let asset = Release.Asset(name: "test", size: 3,
        digest: "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", browserDownloadUrl: "")
    try Updates.verify(Data("abc".utf8), for: asset)
    for text in ["", "abcd", "abd"] {
        #expect(throws: CLIError.self) { try Updates.verify(Data(text.utf8), for: asset) }
    }
}

@Test func invalidArchiveDoesNotReplaceOrRemoveAnExistingApp() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let app = root.appendingPathComponent("Pairtrail.app", isDirectory: true)
    try files.createDirectory(at: app, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: root) }
    let sentinel = app.appendingPathComponent("sentinel")
    try Data("unchanged".utf8).write(to: sentinel)
    for version in ["9.0.0", Release.current, "0.0.0"] {
        #expect(throws: CLIError.self) {
            try Installer.replace(at: app, with: Data("damaged".utf8), version: version)
        }
        #expect(try Data(contentsOf: sentinel) == Data("unchanged".utf8))
        #expect(try files.contentsOfDirectory(atPath: root.path) == ["Pairtrail.app"])
    }
}
#endif
