import Foundation

struct AppVersion: Equatable, Comparable, Sendable {
    let major: Int
    let minor: Int
    let patch: Int

    var tag: String { "v\(major).\(minor).\(patch)" }
    var displayString: String { "\(major).\(minor).\(patch)" }

    static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

/// A newer release published on GitHub.
struct AvailableUpdate: Equatable, Sendable {
    let tag: String
    let page: URL
}

/// Asks GitHub for the latest release. Only tells the user; never downloads or replaces anything.
enum UpdateCheck {
    static let repository = "akiRAM2/QuotaBar"
    static let fallbackVersionString = "1.0.7"
    static let latestReleaseAPIURL = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
    static let releasesFallbackURL = URL(string: "https://github.com/\(repository)/releases/latest")!

    static var currentVersionString: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? fallbackVersionString
    }

    static var current: AppVersion {
        parseTag(currentVersionString) ?? AppVersion(major: 0, minor: 0, patch: 0)
    }

    /// Reads a release tag such as "v1.0", "v1.0.7", or "1.2.3" as a semantic version.
    static func parseTag(_ raw: String?) -> AppVersion? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        if text.first == "v" || text.first == "V" {
            text.removeFirst()
        }
        guard !text.isEmpty else { return nil }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var numbers: [Int] = []
        numbers.reserveCapacity(3)
        for part in parts {
            guard !part.isEmpty,
                  part.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let value = Int(part), value >= 0 else { return nil }
            numbers.append(value)
        }
        return AppVersion(
            major: numbers[0],
            minor: numbers.count > 1 ? numbers[1] : 0,
            patch: numbers.count > 2 ? numbers[2] : 0
        )
    }

    private struct GitHubRelease: Decodable {
        let tag_name: String?
        let html_url: String?
        let draft: Bool?
        let prerelease: Bool?
    }

    /// The update to show, or nil when the release is not newer than the running build.
    static func fromRelease(_ data: Data, current: AppVersion = Self.current) -> AvailableUpdate? {
        guard let release = try? JSONDecoder().decode(GitHubRelease.self, from: data) else { return nil }
        if release.draft == true || release.prerelease == true { return nil }
        guard let tag = release.tag_name?.trimmingCharacters(in: .whitespacesAndNewlines),
              let latest = parseTag(tag),
              latest > current else { return nil }
        let page: URL
        if let rawURL = release.html_url,
           let candidate = URL(string: rawURL),
           candidate.scheme?.lowercased() == "https",
           candidate.host?.lowercased() == "github.com" {
            page = candidate
        } else {
            page = releasesFallbackURL
        }
        return AvailableUpdate(tag: tag, page: page)
    }

    static func fetch(session: URLSession = .shared, current: AppVersion = Self.current) async throws -> AvailableUpdate? {
        var request = URLRequest(url: latestReleaseAPIURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("QuotaBar-macOS/\(currentVersionString)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        return fromRelease(data, current: current)
    }
}
