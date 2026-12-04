import Foundation
import Testing
@testable import FireflyCore

struct GitHubReleaseServiceTests {
    @Test(arguments: ["team/firefly", " \tteam/firefly\r\n"])
    func latestStableUsesReleasesEndpoint(repository: String) async throws {
        let release = try makeRelease("v1.2.0")
        let service = GitHubReleaseService(http: StubHTTP { request in
            #expect(request.url?.absoluteString == "https://api.github.com/repos/team/firefly/releases?per_page=100")
            #expect(request.value(forHTTPHeaderField: "User-Agent") == "Firefly/1.0.0")
            #expect(request.value(forHTTPHeaderField: "Accept") == "application/vnd.github+json")
            return (200, try JSONEncoder().encode([release]))
        })
        let result = try await service.fetch(repository: repository, includePrereleases: false, version: "1.0.0")
        #expect(result == release)
        #expect(result?.publishedAt != nil)
    }

    @Test func includesPrereleasesAndExcludesDraftsAndInvalidTags() async throws {
        let candidates = try [makeRelease("v2.0.0-beta.10", prerelease: true), makeRelease("v3.0.0", draft: true),
                              makeRelease("nightly"), makeRelease("v1.9.0"), makeRelease("v2.0.0-beta.2", prerelease: true)]
        let service = GitHubReleaseService(http: StubHTTP { request in
            #expect(request.url?.path == "/repos/team/firefly/releases")
            return (200, try JSONEncoder().encode(candidates))
        })
        let result = try await service.fetch(repository: "team/firefly", includePrereleases: true, version: "1.0.0")
        #expect(result == candidates.first)
        let all = try await service.fetchReleases(repository: "team/firefly", includePrereleases: true, version: "1.0.0")
        #expect(all.map(\.tag_name) == ["v2.0.0-beta.10", "v2.0.0-beta.2", "v1.9.0"])
    }

    @Test(arguments: [true, false]) func stableCheckFiltersUnpublishedOrPreviewRelease(draft: Bool) async throws {
        let release = try makeRelease("2.0.0", prerelease: !draft, draft: draft)
        let service = GitHubReleaseService(http: StubHTTP { _ in (200, try JSONEncoder().encode([release])) })
        let result = try await service.fetch(repository: "team/firefly", includePrereleases: false, version: "1.0.0")
        #expect(result == nil)
    }

    @Test func fetchReleasesSortsDescendingAndDeduplicatesSemanticVersions() async throws {
        let releases = try [
            makeRelease("v1.1.0"),
            makeRelease("v1.3.0"),
            makeRelease("1.2.0"),
            makeRelease("v1.2.0"),
            makeRelease("v1.4.0-rc.1", prerelease: true),
            makeRelease("v1.5.0", draft: true),
        ]
        let service = GitHubReleaseService(http: StubHTTP { _ in (200, try JSONEncoder().encode(releases)) })
        let stable = try await service.fetchReleases(repository: "team/firefly", includePrereleases: false, version: "1.0.0")
        #expect(stable.map(\.tag_name) == ["v1.3.0", "1.2.0", "v1.1.0"])
    }

    @Test func formattedNotesStripsFullChangelogFooterWhenRequested() throws {
        let release = try makeRelease(
            "v0.1.5",
            body: "- Fix popover shift\n- Add liquid glass polish\n\n**Full Changelog**: [`v0.1.4...v0.1.5`](https://github.com/vczyh/firefly/compare/v0.1.4...v0.1.5)\n"
        )
        #expect(release.formattedNotes(stripFullChangelogFooter: false).contains("**Full Changelog**"))
        #expect(release.formattedNotes(stripFullChangelogFooter: true) == "- Fix popover shift\n- Add liquid glass polish")

        let footerOnly = try makeRelease("v0.1.6", body: "**Full Changelog**: v0.1.5...v0.1.6")
        #expect(footerOnly.formattedNotes(stripFullChangelogFooter: true) == "**Full Changelog**: v0.1.5...v0.1.6")

        let empty = try makeRelease("v0.1.7", body: "   \n ")
        #expect(empty.formattedNotes(stripFullChangelogFooter: true) == "No release notes provided.")
    }

    @Test func notFoundReturnsNil() async throws {
        let service = GitHubReleaseService(http: StubHTTP { _ in (404, Data()) })
        let result = try await service.fetch(repository: "team/firefly", includePrereleases: false, version: "1.0.0")
        #expect(result == nil)
    }

    @Test func rateLimitExplained() async throws {
        let service = GitHubReleaseService(http: StubHTTP { _ in (403, Data()) })
        do {
            _ = try await service.fetch(repository: "team/firefly", includePrereleases: true, version: "1.0.0")
            Issue.record("Expected a rate limit error")
        } catch let error as UpdateError {
            #expect(error.localizedDescription.contains("rate limit"))
        }
    }

    @Test(arguments: ["owner", "/repo", "../repo", "team/name/extra", "team/repo?", "team/re\npo"])
    func rejectsInvalidRepoBeforeRequest(_ repo: String) async {
        let service = GitHubReleaseService(http: StubHTTP { _ in
            Issue.record("Unexpected network request")
            return (404, Data())
        })
        await #expect(throws: UpdateError.self) {
            try await service.fetch(repository: repo, includePrereleases: false, version: "1.0.0")
        }
    }

    @Test func matchesArchiveAndItsChecksum() throws {
        let release = try makeRelease("v1.2.0", assets: ["symbols.zip", "Firefly-1.1.0.zip", "other.sha256",
                                                       "Firefly-1.2.0.zip.sha256", "Firefly-1.2.0.zip"])
        #expect(release.zip?.name == "Firefly-1.2.0.zip")
        #expect(release.checksum?.name == "Firefly-1.2.0.zip.sha256")
        let manifest = try makeRelease("v2.0.0", assets: ["app.zip", "app.zip.sha256", "checksums.txt"])
        #expect(manifest.zip?.name == "app.zip")
        #expect(manifest.checksum?.name == "checksums.txt")
        #expect(try makeRelease("v1.0.0", assets: ["a.zip", "b.zip"]).zip == nil)
        #expect(try makeRelease("v1.0.0", assets: ["Firefly.dmg", "unrelated.sha256"]).checksum == nil)
    }

    @Test func bareChecksumHasNoMatchingArchive() throws {
        let release = try makeRelease("v1.0.0", assets: [".sha256"])
        #expect(release.zip == nil)
        #expect(release.checksum == nil)
    }
}

