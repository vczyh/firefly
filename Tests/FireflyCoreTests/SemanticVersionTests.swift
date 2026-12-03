import Testing
@testable import FireflyCore

struct SemanticVersionTests {
    @Test func parsesTagAndMetadata() throws {
        let version = try #require(SemanticVersion("v12.34.56-beta-2.0+build.004"))
        #expect(version.major == 12)
        #expect(version.minor == 34)
        #expect(version.patch == 56)
        #expect(version.prerelease == ["beta-2", "0"])
        #expect(version.buildMetadata == "build.004")
        #expect(version.description == "12.34.56-beta-2.0+build.004")
        #expect(version == SemanticVersion("12.34.56-beta-2.0"))
    }

    @Test(arguments: ["", "v", "1.2", "1.02.0", "01.0.0", "1.0.00", "1.0.0-", "1.0.0-01",
                      "1.0.0-a..b", "1.0.0+", "1.0.0+one+two", "1.0.0-a\n", "1.0.0+β"])
    func rejectsInvalidVersion(_ input: String) { #expect(SemanticVersion(input) == nil) }

    @Test func precedence() throws {
        let ordered = ["1.0.0-alpha", "1.0.0-alpha.1", "1.0.0-alpha.20",
                       "1.0.0-alpha.9999999999999999999999", "1.0.0-alpha.beta",
                       "1.0.0-beta", "1.0.0-beta.2", "1.0.0-beta.11", "1.0.0-rc.1",
                       "1.0.0", "1.0.1", "1.1.0", "2.0.0"]
        let versions = try ordered.map { try #require(SemanticVersion($0)) }
        for (lower, higher) in zip(versions, versions.dropFirst()) { #expect(lower < higher) }
    }
}

