import Foundation
import Combine
import AppKit

@MainActor
public final class UpdateCoordinator: ObservableObject {
    public enum State {
        case idle
        case checking
        case upToDate(checkedAt: Date)
        case available(ReleaseInfo)
        case downloading(ReleaseInfo, progress: Double)
        case verifying(ReleaseInfo)
        case readyToInstall(stagedAppURL: URL, release: ReleaseInfo)
        case installing(ReleaseInfo)
        case failed(String)
    }

    @Published public private(set) var state: State = .idle
    public let preferences: PreferencesStore
    private let service: GitHubReleaseService
    private let downloader: any AssetDownloading
    private let http: any HTTPDataFetching
    private let currentVersion: String
    private let expectedBundleIdentifier: String
    private let terminate: () -> Void
    private var scheduler: Task<Void, Never>?
    private var stagingRoot: URL?
    private var selectedReleases: [ReleaseInfo] = []

    public init(
        preferences: PreferencesStore,
        currentVersion: String = AppMetadata.currentVersion,
        expectedBundleIdentifier: String = AppMetadata.bundleIdentifier,
        http: any HTTPDataFetching = URLSession.shared,
        downloader: (any AssetDownloading)? = nil,
        terminate: @escaping () -> Void = { NSApp.terminate(nil) }
    ) {
        self.preferences = preferences
        self.currentVersion = currentVersion
        self.expectedBundleIdentifier = expectedBundleIdentifier
        self.http = http
        self.downloader = downloader ?? AssetDownloader(version: currentVersion)
        self.terminate = terminate
        service = GitHubReleaseService(http: http)
    }

    public var availableRelease: ReleaseInfo? { selectedReleases.first }
    public var availableReleases: [ReleaseInfo] { selectedReleases }
    public var isBusy: Bool {
        switch state {
        case .checking, .downloading, .verifying, .installing: true
        default: false
        }
    }
    public var statusMessage: String {
        switch state {
        case .idle: "Updates are ready to check."
        case .checking: "Checking GitHub…"
        case .upToDate: "You're up to date."
        case .available(let release): "\(release.tag_name) is available."
        case .downloading(_, let progress): "Downloading… \(Int(progress * 100))%"
        case .verifying: "Verifying and preparing the update…"
        case .readyToInstall: "Ready to install."
        case .installing: "Installing and relaunching…"
        case .failed(let message): message
        }
    }

    public func startScheduler() {
        scheduler?.cancel()
        scheduler = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            while !Task.isCancelled {
                guard let self else { return }
                let elapsed = Date().timeIntervalSince(self.preferences.lastUpdateCheckDate ?? .distantPast)
                if self.preferences.autoCheckForUpdates,
                   elapsed >= Double(self.preferences.updateCheckIntervalHours) * 3600 {
                    await self.checkForUpdates(userInitiated: false)
                }
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    public func stopScheduler() {
        scheduler?.cancel()
        scheduler = nil
    }

    public func checkForUpdates(userInitiated: Bool) async {
        guard !isBusy else { return }
        if case .readyToInstall = state {
            guard userInitiated else { return }
            cleanStaging()
        }
        selectedReleases = []
        state = .checking
        defer { preferences.lastUpdateCheckDate = Date() }
        do {
            let releases = try await service.fetchReleases(repository: AppMetadata.githubRepository,
                                                           includePrereleases: preferences.includePrereleases,
                                                           version: currentVersion)
            guard let current = SemanticVersion(currentVersion) else {
                throw UpdateError.message("The installed version is not a valid semantic version.")
            }
            let newer = releases.filter { release in
                guard let candidate = SemanticVersion(release.tag_name) else { return false }
                return candidate > current
            }
            if let release = newer.first,
               userInitiated || preferences.skippedVersion != release.tag_name {
                selectedReleases = newer
                state = .available(release)
            } else {
                selectedReleases = []
                state = .upToDate(checkedAt: Date())
            }
        } catch { state = .failed(error.localizedDescription) }
    }

    public func skipVersion(_ tag: String) {
        guard !isBusy else { return }
        preferences.skippedVersion = tag
        selectedReleases = []
        cleanStaging()
        state = .idle
    }

    public func downloadAndStage(release: ReleaseInfo) async {
        guard !isBusy else { return }
        if selectedReleases.first != release {
            selectedReleases = [release]
        }
        cleanStaging()
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("Firefly-update-\(UUID().uuidString)", isDirectory: true)
        stagingRoot = root
        state = .downloading(release, progress: 0)
        do {
            guard let asset = release.zip else { throw UpdateError.message("This release has no ZIP download.") }
            guard let checksum = release.checksum else {
                throw UpdateError.message("This release has no SHA-256 checksum for the update.")
            }
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            let archive = root.appendingPathComponent("update.zip")
            try await downloader.download(from: asset.browser_download_url, to: archive) { [weak self] progress in
                Task { @MainActor in
                    guard let self, self.stagingRoot == root, case .downloading = self.state,
                          progress.isFinite else { return }
                    self.state = .downloading(release, progress: min(1, max(0, progress)))
                }
            }
            state = .verifying(release)
            var request = URLRequest(url: checksum.browser_download_url)
            request.setValue("Firefly/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await http.data(for: request)
            guard let response = response as? HTTPURLResponse, response.statusCode == 200,
                  let text = String(data: data, encoding: .utf8),
                  let expected = ChecksumVerifier.expectedHash(for: asset.name, in: text) else {
                throw UpdateError.message("The checksum file has no SHA-256 entry for \(asset.name).")
            }
            let valid = try await Task.detached {
                try ChecksumVerifier.verify(fileURL: archive, expected: expected)
            }.value
            guard valid else { throw UpdateError.message("SHA-256 mismatch. The update was rejected.") }
            let identifier = expectedBundleIdentifier
            let app = try await Task.detached {
                try UpdateInstaller.extractAndValidate(archive: archive, directory: root.appendingPathComponent("extracted"),
                                                       expectedBundleIdentifier: identifier)
            }.value
            state = .readyToInstall(stagedAppURL: app, release: release)
        } catch {
            cleanStaging()
            state = .failed(error.localizedDescription)
        }
    }

    public func installAndRelaunch(stagedAppURL: URL, targetAppURL: URL = Bundle.main.bundleURL) {
        guard case .readyToInstall(let staged, let release) = state,
              staged == stagedAppURL, let root = stagingRoot else { return }
        state = .installing(release)
        do {
            try UpdateInstaller.installAndRelaunch(stagedAppURL: stagedAppURL, targetAppURL: targetAppURL,
                                                  stagingRoot: root, expectedBundleIdentifier: expectedBundleIdentifier,
                                                  terminate: terminate)
        } catch {
            cleanStaging()
            state = .failed(error.localizedDescription)
        }
    }

    public func applicationWillTerminate() {
        stopScheduler()
        if case .installing = state { return } // The replacement helper now owns the staging directory.
        cleanStaging()
    }

    private func cleanStaging() {
        if let stagingRoot { try? FileManager.default.removeItem(at: stagingRoot) }
        stagingRoot = nil
    }
}
