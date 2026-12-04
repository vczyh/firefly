import CryptoKit
import Foundation
import Testing
@testable import FireflyCore

private actor FixtureDownloader: AssetDownloading {
    let data: Data
    let expectedURL: URL
    private(set) var destination: URL?

    init(data: Data, expectedURL: URL) {
        self.data = data
        self.expectedURL = expectedURL
    }

    func download(from url: URL, to destination: URL, progress: @escaping @Sendable (Double) -> Void) throws {
        #expect(url == expectedURL)
        self.destination = destination
        progress(0.5)
        try data.write(to: destination)
        progress(1)
    }
}

@discardableResult
private func run(_ executable: String, _ arguments: [String], environment: [String: String]? = nil) throws -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.environment = environment
    try process.run()
    process.waitUntilExit()
    return process.terminationStatus
}

private enum Fixture: CaseIterable {
    case valid, unsupportedInstallTarget, badDigest, missingChecksum, mismatchedFilename, wrongIdentifier, missingExecutable, notExecutable
}

@MainActor
struct UpdateCoordinatorAndInstallerTests {
    @Test(arguments: ["v2.0.0", "v1.2.0", "v1.0.0"])
    func comparesInstalledVersion(tag: String) async throws {
        let suite = try DefaultsSuite()
        let prefs = PreferencesStore(defaults: suite.defaults)
        let release = try makeRelease(tag)
        let http = StubHTTP { _ in (200, try JSONEncoder().encode([release])) }
        let updater = UpdateCoordinator(preferences: prefs, currentVersion: "1.2.0", http: http)
        await updater.checkForUpdates(userInitiated: true)
        if tag == "v2.0.0" {
            guard case .available(let found) = updater.state else { Issue.record("Expected available"); return }
            #expect(found == release)
            #expect(updater.availableReleases == [release])
        } else {
            guard case .upToDate = updater.state else { Issue.record("Expected up to date"); return }
            #expect(updater.availableRelease == nil)
            #expect(updater.availableReleases.isEmpty)
        }
        #expect(prefs.lastUpdateCheckDate != nil)
    }

    @Test(arguments: [false, true])
    func aggregatesIntermediateReleasesInDescendingOrder(includePrereleases: Bool) async throws {
        let suite = try DefaultsSuite()
        let prefs = PreferencesStore(defaults: suite.defaults)
        prefs.includePrereleases = includePrereleases
        let releases = try [
            makeRelease("v0.1.3", body: "- Added v0.1.3"),
            makeRelease("v0.1.5", body: "- Added v0.1.5"),
            makeRelease("v0.1.4-beta.1", prerelease: true, body: "- Beta change"),
            makeRelease("v0.1.4", body: "- Added v0.1.4"),
            makeRelease("v0.1.2", body: "- Installed version"),
            makeRelease("v0.1.1", body: "- Older version"),
            makeRelease("v0.1.6", draft: true, body: "- Draft"),
        ]
        let http = StubHTTP { _ in (200, try JSONEncoder().encode(releases)) }
        let updater = UpdateCoordinator(preferences: prefs, currentVersion: "0.1.2", http: http)
        await updater.checkForUpdates(userInitiated: true)
        #expect(updater.availableRelease?.tag_name == "v0.1.5")
        let expected = includePrereleases
            ? ["v0.1.5", "v0.1.4", "v0.1.4-beta.1", "v0.1.3"]
            : ["v0.1.5", "v0.1.4", "v0.1.3"]
        #expect(updater.availableReleases.map(\.tag_name) == expected)

        updater.skipVersion("v0.1.5")
        #expect(updater.availableRelease == nil)
        #expect(updater.availableReleases.isEmpty)
    }

    @Test(arguments: [false, true])
    func usesOfficialRepositoryDespiteLegacyPreference(includePrereleases: Bool) async throws {
        let suite = try DefaultsSuite()
        suite.defaults.set("old/custom-source", forKey: "githubRepository")
        let prefs = PreferencesStore(defaults: suite.defaults)
        prefs.includePrereleases = includePrereleases
        let http = StubHTTP { request in
            #expect(request.url?.absoluteString == "https://api.github.com/repos/vczyh/firefly/releases?per_page=100")
            return (404, Data())
        }
        let updater = UpdateCoordinator(preferences: prefs, http: http)
        await updater.checkForUpdates(userInitiated: true)
        guard case .upToDate = updater.state else { Issue.record("Expected completed check"); return }
    }

    @Test func skippedVersionIsOfferedOnlyOnManualCheck() async throws {
        let suite = try DefaultsSuite()
        let prefs = PreferencesStore(defaults: suite.defaults)
        let release = try makeRelease("v2.0.0")
        let http = StubHTTP { _ in (200, try JSONEncoder().encode([release])) }
        let updater = UpdateCoordinator(preferences: prefs, currentVersion: "1.0.0", http: http)
        await updater.checkForUpdates(userInitiated: false)
        #expect(updater.availableRelease == release)
        updater.skipVersion(release.tag_name)
        #expect(prefs.skippedVersion == release.tag_name)
        await updater.checkForUpdates(userInitiated: false)
        #expect(updater.availableRelease == nil)
        await updater.checkForUpdates(userInitiated: true)
        #expect(updater.availableRelease == release)
    }

    @Test func installability() throws {
        let folder = try TemporaryDirectory()
        let app = folder.url.appendingPathComponent("Firefly.app", isDirectory: true)
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: false)
        #expect(UpdateInstaller.evaluateInstallability(bundleURL: app) == .supported(targetAppURL: app))
        #expect(UpdateInstaller.evaluateInstallability(bundleURL: folder.url) == .notBundled)
        #expect(UpdateInstaller.evaluateInstallability(bundleURL: folder.url.appendingPathComponent("AppTranslocation/id/Firefly.app")) == .appTranslocated)
        #expect(UpdateInstaller.evaluateInstallability(bundleURL: app, isReadOnlyVolume: { _ in true }) == .readOnlyVolume)
        let parent = app.deletingLastPathComponent()
        #expect(UpdateInstaller.evaluateInstallability(bundleURL: app, isWritable: { $0 != parent }) == .notWritable(parent))
        #expect(UpdateInstaller.evaluateInstallability(bundleURL: app, isWritable: { $0 != app }) == .notWritable(app))
    }

    @Test(arguments: Fixture.allCases)
    fileprivate func downloadVerifyExtractAndValidate(_ fixture: Fixture) async throws {
        let directory = try TemporaryDirectory()
        let fm = FileManager.default
        let source = directory.url.appendingPathComponent("Firefly.app")
        let contents = source.appendingPathComponent("Contents")
        let macOS = contents.appendingPathComponent("MacOS")
        try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
        let identifier = "com.example.Firefly"
        let plist = ["CFBundleIdentifier": fixture == .wrongIdentifier ? "com.example.Other" : identifier,
                     "CFBundleExecutable": "Firefly"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        if fixture != .missingExecutable {
            let executable = macOS.appendingPathComponent("Firefly")
            try Data("fixture executable".utf8).write(to: executable)
            try fm.setAttributes([.posixPermissions: fixture == .notExecutable ? 0o644 : 0o755], ofItemAtPath: executable.path)
        }
        let zipName = "Firefly-2.0.0.zip"
        let archive = directory.url.appendingPathComponent(zipName)
        try #require(run("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", source.path, archive.path]) == 0)
        let bytes = try Data(contentsOf: archive)
        let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let release = try makeRelease("v2.0.0", assets: fixture == .missingChecksum ? [zipName] : [zipName, "checksums.txt"])
        let http = StubHTTP { request in
            if request.url?.path.hasSuffix("/releases") == true { return (200, try JSONEncoder().encode([release])) }
            #expect(request.url == release.checksum?.browser_download_url)
            #expect(request.value(forHTTPHeaderField: "User-Agent") == "Firefly/1.0.0")
            let filename = fixture == .mismatchedFilename ? "unrelated.zip" : zipName
            return (200, Data("\(hash)  \(filename)\n".utf8))
        }
        let url = try #require(release.zip?.browser_download_url)
        let downloader = FixtureDownloader(data: fixture == .badDigest ? bytes + Data([1]) : bytes, expectedURL: url)
        let suite = try DefaultsSuite()
        let updater = UpdateCoordinator(preferences: PreferencesStore(defaults: suite.defaults), currentVersion: "1.0.0",
                                        expectedBundleIdentifier: identifier, http: http, downloader: downloader)
        await updater.checkForUpdates(userInitiated: true)
        let found = try #require(updater.availableRelease)
        await updater.downloadAndStage(release: found)
        let downloaded = await downloader.destination
        if fixture == .missingChecksum {
            #expect(downloaded == nil)
            guard case .failed(let message) = updater.state else { Issue.record("Expected missing checksum error"); return }
            #expect(message.contains("no SHA-256 checksum"))
            return
        }
        let root = try #require(downloaded).deletingLastPathComponent()
        switch (fixture, updater.state) {
        case (.valid, .readyToInstall(let app, let stagedRelease)):
            #expect(stagedRelease == release)
            var relationship = FileManager.URLRelationship.other
            try fm.getRelationship(&relationship, ofDirectoryAt: root, toItemAt: app)
            #expect(relationship == .contains)
            #expect(try String(contentsOf: app.appendingPathComponent("Contents/MacOS/Firefly"), encoding: .utf8) == "fixture executable")
            try UpdateInstaller.validate(app: app, expectedBundleIdentifier: identifier)
            let target = directory.url.appendingPathComponent("Installed Firefly.app")
            try fm.copyItem(at: source, to: target)
            try #require(run("/usr/bin/xattr", ["-w", "com.apple.quarantine", "0081;00000000;test;", app.path]) == 0)
            let process = try UpdateInstaller.prepareInstallation(stagedAppURL: app, targetAppURL: target, stagingRoot: root,
                                                                  expectedBundleIdentifier: identifier)
            let work = try #require(process.currentDirectoryURL)
            defer { try? fm.removeItem(at: work) }
            let arguments = try #require(process.arguments)
            #expect(arguments.count == 5)
            #expect(arguments[1] == String(ProcessInfo.processInfo.processIdentifier))
            #expect(arguments[2] == target.standardizedFileURL.path)
            let replacement = URL(fileURLWithPath: arguments[3])
            #expect(replacement.lastPathComponent == "replacement.app")
            try UpdateInstaller.validate(app: replacement, expectedBundleIdentifier: identifier)
            let attributes = Process()
            attributes.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
            attributes.arguments = [replacement.path]
            let output = Pipe()
            attributes.standardOutput = output
            try attributes.run()
            let names = output.fileHandleForReading.readDataToEndOfFile()
            attributes.waitUntilExit()
            #expect(attributes.terminationStatus == 0)
            #expect(!String(decoding: names, as: UTF8.self).contains("com.apple.quarantine"))
            updater.skipVersion(release.tag_name)
        case (.unsupportedInstallTarget, .readyToInstall(let app, _)):
            updater.installAndRelaunch(stagedAppURL: app, targetAppURL: directory.url)
            guard case .failed(let message) = updater.state else { Issue.record("Expected installation to fail"); return }
            #expect(message == InstallabilityStatus.notBundled.explanation)
        case (.badDigest, .failed(let message)): #expect(message.contains("SHA-256 mismatch"))
        case (.mismatchedFilename, .failed(let message)): #expect(message.contains("no SHA-256 entry"))
        case (.wrongIdentifier, .failed(let message)): #expect(message.contains("identity"))
        case (.missingExecutable, .failed), (.notExecutable, .failed): break
        default: Issue.record("Unexpected state for \(fixture): \(updater.statusMessage)")
        }
        #expect(!fm.fileExists(atPath: root.path))
    }

    @Test(arguments: [true, false])
    func helperReplacesOrRollsBackWithQuotedPaths(relaunchSucceeds: Bool) throws {
        let directory = try TemporaryDirectory()
        let fm = FileManager.default
        let target = directory.url.appendingPathComponent("Firefly's $test.app")
        let work = directory.url.appendingPathComponent(".Firefly-update-test space")
        let staged = work.appendingPathComponent("replacement.app")
        let root = directory.url.appendingPathComponent("download cache")
        let commands = directory.url.appendingPathComponent("commands")
        for url in [target, staged, root, commands] { try fm.createDirectory(at: url, withIntermediateDirectories: true) }
        try Data("old".utf8).write(to: target.appendingPathComponent("version"))
        try Data("new".utf8).write(to: staged.appendingPathComponent("version"))
        let open = commands.appendingPathComponent("open")
        try """
        #!/bin/sh
        [ "$1" = -n ] && [ "$2" = "$EXPECTED_APP" ] || exit 2
        cat "$2/version" >> "$LAUNCH_LOG"
        [ "$FAIL_NEW" = no ] || [ "$(cat "$2/version")" = old ]
        """.write(to: open, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: open.path)
        let helper = work.appendingPathComponent("install.sh")
        try UpdateInstaller.updaterScript.write(to: helper, atomically: true, encoding: .utf8)
        let log = directory.url.appendingPathComponent("launches")
        let env = ["PATH": commands.path + ":/usr/bin:/bin", "FAIL_NEW": relaunchSucceeds ? "no" : "yes",
                   "LAUNCH_LOG": log.path, "EXPECTED_APP": target.path]
        let status = try run("/bin/sh", [helper.path, "2147483647", target.path, staged.path, root.path], environment: env)
        #expect((status == 0) == relaunchSucceeds)
        #expect(try String(contentsOf: target.appendingPathComponent("version"), encoding: .utf8) == (relaunchSucceeds ? "new" : "old"))
        #expect(try String(contentsOf: log, encoding: .utf8) == (relaunchSucceeds ? "new" : "newold"))
        #expect(!fm.fileExists(atPath: work.path))
        if relaunchSucceeds { #expect(!fm.fileExists(atPath: root.path)) }
    }
}

