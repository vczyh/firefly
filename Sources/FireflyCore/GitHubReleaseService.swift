import Foundation

public protocol HTTPDataFetching: Sendable {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

extension URLSession: HTTPDataFetching {
    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await data(for: request, delegate: nil)
    }
}

public struct ReleaseInfo: Codable, Sendable, Equatable {
    public struct Asset: Codable, Sendable, Equatable {
        public let name: String
        public let browser_download_url: URL

        public init(name: String, browser_download_url: URL) {
            self.name = name
            self.browser_download_url = browser_download_url
        }
    }
    public let tag_name: String
    public let name: String?
    public let body: String?
    public let html_url: URL
    public let published_at: String?
    public let prerelease: Bool
    public let draft: Bool
    public let assets: [Asset]

    public var publishedAt: Date? {
        guard let published_at else { return nil }
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: published_at) { return date }
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter.date(from: published_at)
    }
    public var zip: Asset? {
        let version = tag_name.hasPrefix("v") ? String(tag_name.dropFirst()) : tag_name
        let archives = assets.filter { $0.name.hasSuffix(".zip") }
        if let exact = archives.first(where: { $0.name == "Firefly-\(version).zip" }) { return exact }
        let branded = archives.filter { $0.name.hasPrefix("Firefly-") }
        if branded.count == 1 { return branded[0] }
        return archives.count == 1 ? archives[0] : nil
    }
    public var checksum: Asset? {
        assets.first { $0.name == "checksums.txt" }
            ?? zip.flatMap { archive in assets.first { $0.name == "\(archive.name).sha256" } }
    }
    public func formattedNotes(stripFullChangelogFooter: Bool = false) -> String {
        guard let body else { return "No release notes provided." }
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "No release notes provided." }
        guard stripFullChangelogFooter else { return trimmed }
        let lines = trimmed.components(separatedBy: .newlines)
        var end = lines.count
        while end > 0 {
            let line = lines[end - 1].trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("**Full Changelog**:") {
                end -= 1
            } else {
                break
            }
        }
        let cleaned = lines[..<end].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? trimmed : cleaned
    }
}

public enum UpdateError: LocalizedError {
    case message(String)
    public var errorDescription: String? {
        switch self { case .message(let text): text }
    }
}

public struct GitHubReleaseService: Sendable {
    private let http: any HTTPDataFetching
    public init(http: any HTTPDataFetching = URLSession.shared) { self.http = http }

    public func fetch(repository: String, includePrereleases: Bool, version: String) async throws -> ReleaseInfo? {
        try await fetchReleases(repository: repository, includePrereleases: includePrereleases, version: version).first
    }

    public func fetchReleases(repository: String, includePrereleases: Bool, version: String) async throws -> [ReleaseInfo] {
        let repository = repository.trimmingCharacters(in: .whitespacesAndNewlines)
        guard repository.range(of: #"^[A-Za-z0-9_-][A-Za-z0-9_.-]*/[A-Za-z0-9_-][A-Za-z0-9_.-]*\z"#, options: .regularExpression) != nil,
              let url = URL(string: "https://api.github.com/repos/\(repository)/releases?per_page=100") else {
            throw UpdateError.message("Enter a GitHub repository as owner/repo.")
        }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Firefly/\(version)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await http.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 404 { return [] }
        if status == 403 { throw UpdateError.message("GitHub denied the request or its rate limit was reached. Try again later.") }
        guard status == 200 else { throw UpdateError.message("GitHub returned HTTP \(status ?? 0).") }
        let releases = try JSONDecoder().decode([ReleaseInfo].self, from: data)
        let sorted = releases.compactMap { release -> (ReleaseInfo, SemanticVersion)? in
            guard !release.draft, includePrereleases || !release.prerelease,
                  let version = SemanticVersion(release.tag_name) else { return nil }
            return (release, version)
        }.sorted { $0.1 > $1.1 }
        var seen: [SemanticVersion] = []
        return sorted.compactMap { item in
            guard !seen.contains(item.1) else { return nil }
            seen.append(item.1)
            return item.0
        }
    }
}
