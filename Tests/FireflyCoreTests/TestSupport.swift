import Foundation
import Testing
@testable import FireflyCore

final class DefaultsSuite {
    private let name = "FireflyTests.\(UUID().uuidString)"
    let defaults: UserDefaults

    init() throws { defaults = try #require(UserDefaults(suiteName: name)) }
    deinit { defaults.removePersistentDomain(forName: name) }
}

final class TemporaryDirectory {
    let url = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        .appendingPathComponent("FireflyTests-\(UUID().uuidString)", isDirectory: true)
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false) }
    deinit { try? FileManager.default.removeItem(at: url) }
}

final class TestPower: PowerAssertionControlling {
    var allowDisplaySleep: Bool?
    func activate(allowDisplaySleep: Bool) { self.allowDisplaySleep = allowDisplaySleep }
    func release() { allowDisplaySleep = nil }
}

struct StubHTTP: HTTPDataFetching {
    let respond: @Sendable (URLRequest) throws -> (Int, Data)

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let (status, data) = try respond(request)
        let url = try #require(request.url)
        let response = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
        return (data, response)
    }
}

func makeRelease(_ tag: String, prerelease: Bool = false, draft: Bool = false,
                 body: String? = "Release notes", assets: [String] = []) throws -> ReleaseInfo {
    let base = try #require(URL(string: "https://github.com/example/firefly/releases"))
    return ReleaseInfo(tag_name: tag, name: "Release \(tag)", body: body,
                       html_url: base.appendingPathComponent("tag/\(tag)"), published_at: "2025-05-02T12:34:56.123Z",
                       prerelease: prerelease, draft: draft,
                       assets: assets.map { ReleaseInfo.Asset(name: $0, browser_download_url: base.appendingPathComponent($0)) })
}

