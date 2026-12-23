import Foundation

struct Release {
    static let current = "1.3.0"
    static let repository = "https://github.com/sbabicz-labs/pairtrail"
    static let endpoint = "https://api.github.com/repositories/1509119283/releases/latest"

    struct Asset: Decodable {
        let name: String
        let size: Int
        let digest: String
        let browserDownloadUrl: String
        var sha256: String { String(digest.dropFirst(7)) }
    }

    let version: String
    let archive: Asset
    let sums: Asset

    static func validHash(_ hash: String) -> Bool {
        hash.utf8.count == 64 && hash.allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    // Only canonical stable versions can appear in a URL, notice or filename.
    static func validVersion(_ value: String) -> Bool {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 3 && parts.allSatisfy { part in
            guard let number = UInt32(part) else { return false }
            return part == String(number)
        }
    }

    static func newer(_ version: String, than current: String = current) -> Bool {
        validVersion(version) && validVersion(current) && version.compare(current, options: .numeric) == .orderedDescending
    }

    init(metadata: Data) throws {
        struct Response: Decodable {
            let tagName: String
            let htmlUrl: String
            let draft: Bool
            let prerelease: Bool
            let immutable: Bool
            let assets: [Asset]
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let invalid = CLIError("Could not verify the official immutable Pairtrail release.")
        guard let response = try? decoder.decode(Response.self, from: metadata),
              response.immutable, !response.draft, !response.prerelease,
              response.tagName.hasPrefix("v"),
              response.htmlUrl == "\(Self.repository)/releases/tag/\(response.tagName)" else { throw invalid }
        version = String(response.tagName.dropFirst())
        guard Self.validVersion(version) else { throw invalid }

        func asset(_ name: String, maximum: Int) throws -> Asset {
            let matches = response.assets.filter { $0.name == name }
            let path = "\(Self.repository)/releases/download/\(response.tagName)/\(name)"
            guard matches.count == 1, let file = matches.first, file.browserDownloadUrl == path,
                  (1...maximum).contains(file.size), file.digest.hasPrefix("sha256:"),
                  Self.validHash(file.sha256) else { throw invalid }
            return file
        }
        archive = try asset("Pairtrail-\(version)-macOS-universal.zip", maximum: 16 * 1024 * 1024)
        sums = try asset("SHA256SUMS", maximum: 64 * 1024)
    }

    func verifyChecksums(_ data: Data) throws {
        guard let text = String(data: data, encoding: .utf8) else { throw CLIError("Invalid SHA256SUMS encoding.") }
        let matching = text.split(whereSeparator: \.isNewline).filter { $0.contains(archive.name) }
        guard matching.count == 1, matching.first == "\(archive.sha256)  \(archive.name)" else {
            throw CLIError("SHA256SUMS does not match the release archive.")
        }
    }
}
