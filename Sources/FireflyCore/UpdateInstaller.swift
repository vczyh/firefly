import Foundation
import AppKit

public enum InstallabilityStatus: Equatable, Sendable {
    case supported(targetAppURL: URL)
    case notBundled
    case appTranslocated
    case readOnlyVolume
    case notWritable(URL)

    public var explanation: String {
        switch self {
        case .supported: "Firefly will restart after installing the update."
        case .notBundled: "Run the packaged Firefly.app to install updates. Reveal the downloaded app and copy it to Applications."
        case .appTranslocated: "Move Firefly to Applications and launch it there before updating."
        case .readOnlyVolume: "Firefly is on a read-only volume. Copy the downloaded app to Applications."
        case .notWritable(let url): "Firefly cannot write to \(url.path). Move the downloaded app to a writable Applications folder."
        }
    }
}

public enum UpdateInstaller {
    public static func evaluateInstallability(
        bundleURL: URL,
        isReadOnlyVolume: (URL) -> Bool = { (try? $0.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true },
        isWritable: (URL) -> Bool = { FileManager.default.isWritableFile(atPath: $0.path) }
    ) -> InstallabilityStatus {
        guard bundleURL.pathExtension == "app" else { return .notBundled }
        if bundleURL.path.contains("/AppTranslocation/") { return .appTranslocated }
        let parent = bundleURL.deletingLastPathComponent()
        if isReadOnlyVolume(parent) { return .readOnlyVolume }
        guard isWritable(parent) else { return .notWritable(parent) }
        guard isWritable(bundleURL) else { return .notWritable(bundleURL) }
        return .supported(targetAppURL: bundleURL)
    }

    public static func extractAndValidate(archive: URL, directory: URL, expectedBundleIdentifier: String) throws -> URL {
        // bsdtar checks archive paths and symbolic links during extraction. Always start with a fresh directory.
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = ["-xf", archive.path, "-C", directory.path, "--exclude", "__MACOSX"]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateError.message("Could not extract the update archive.") }
        let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)
        var apps: [URL] = []
        while let url = enumerator?.nextObject() as? URL {
            if url.pathExtension == "app" {
                apps.append(url)
                enumerator?.skipDescendants()
            }
        }
        guard apps.count == 1, let app = apps.first else {
            throw UpdateError.message("The archive must contain exactly one application.")
        }
        try validate(app: app, expectedBundleIdentifier: expectedBundleIdentifier)
        return app
    }

    public static func validate(app: URL, expectedBundleIdentifier: String) throws {
        let root = app.resolvingSymlinksInPath().standardizedFileURL
        let attributes = try app.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard app.pathExtension == "app", attributes.isDirectory == true, attributes.isSymbolicLink != true else {
            throw UpdateError.message("The update must be an application directory.")
        }
        let plist = root.appendingPathComponent("Contents/Info.plist").resolvingSymlinksInPath()
        guard plist.path.hasPrefix(root.path + "/"),
              try plist.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw UpdateError.message("The application has no valid Info.plist.")
        }
        let data = try Data(contentsOf: plist)
        guard let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == expectedBundleIdentifier,
              let executable = info["CFBundleExecutable"] as? String,
              !executable.isEmpty, !executable.contains("/"), executable != ".", executable != ".." else {
            throw UpdateError.message("The downloaded application's identity is invalid.")
        }
        let binary = root.appendingPathComponent("Contents/MacOS").appendingPathComponent(executable).resolvingSymlinksInPath()
        guard binary.path.hasPrefix(root.path + "/"),
              try binary.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
              FileManager.default.isExecutableFile(atPath: binary.path) else {
            throw UpdateError.message("The downloaded application has no valid executable.")
        }
    }

    // Arguments are passed separately to Process. No application path becomes shell source.
    public static let updaterScript = #"""
    #!/bin/sh
    set -eu
    pid="$1"
    target="$2"
    staged="$3"
    root="$4"
    work="${staged%/*}"
    [ "$work" = "${0%/*}" ] && [ "${work##*/}" != "" ] || exit 1
    backup="$work/original.app"
    exited=false
    finish() {
        status=$?
        trap - EXIT HUP INT TERM
        if [ "$status" -ne 0 ] && [ -e "$backup" ]; then
            if [ -e "$target" ]; then mv "$target" "$work/rejected.app" || exit 1; fi
            mv "$backup" "$target" || exit 1
        fi
        if [ "$status" -ne 0 ] && "$exited"; then open -n "$target" || true; fi
        rm -rf "$work"
        exit "$status"
    }
    trap finish EXIT
    trap 'exit 1' HUP INT TERM
    count=0
    while kill -0 "$pid" 2>/dev/null; do
        count=$((count + 1))
        [ "$count" -lt 120 ] || exit 1
        sleep 1
    done
    exited=true
    mv "$target" "$backup"
    mv "$staged" "$target"
    open -n "$target"
    trap - EXIT HUP INT TERM
    rm -rf "$work" "$root"
    """#

    @MainActor
    public static func installAndRelaunch(
        stagedAppURL: URL, targetAppURL: URL, stagingRoot: URL,
        expectedBundleIdentifier: String,
        terminate: () -> Void = { NSApp.terminate(nil) }
    ) throws {
        let process = try prepareInstallation(stagedAppURL: stagedAppURL, targetAppURL: targetAppURL,
                                              stagingRoot: stagingRoot, expectedBundleIdentifier: expectedBundleIdentifier)
        do { try process.run() }
        catch {
            if let work = process.currentDirectoryURL { try? FileManager.default.removeItem(at: work) }
            throw error
        }
        terminate()
    }

    static func prepareInstallation(stagedAppURL: URL, targetAppURL: URL, stagingRoot: URL,
                                    expectedBundleIdentifier: String) throws -> Process {
        let status = evaluateInstallability(bundleURL: targetAppURL)
        guard case .supported = status else { throw UpdateError.message(status.explanation) }
        try validate(app: stagedAppURL, expectedBundleIdentifier: expectedBundleIdentifier)
        let manager = FileManager.default
        let target = targetAppURL.standardizedFileURL
        let root = stagingRoot.resolvingSymlinksInPath().standardizedFileURL
        let staged = stagedAppURL.resolvingSymlinksInPath().standardizedFileURL
        guard staged.path.hasPrefix(root.path + "/"), !target.resolvingSymlinksInPath().path.hasPrefix(root.path + "/"),
              root.deletingLastPathComponent().path == manager.temporaryDirectory.resolvingSymlinksInPath().path,
              root.lastPathComponent.hasPrefix("Firefly-update-") else {
            throw UpdateError.message("Invalid update staging directory.")
        }
        try validate(app: target, expectedBundleIdentifier: expectedBundleIdentifier)

        // Prepare and validate a copy on the target volume so both replacement moves are renames.
        let work = target.deletingLastPathComponent().appendingPathComponent(".Firefly-update-\(UUID().uuidString)")
        try manager.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let replacement = work.appendingPathComponent("replacement.app")
        let script = work.appendingPathComponent("install.sh")
        do {
            try manager.copyItem(at: staged, to: replacement)
            try validate(app: replacement, expectedBundleIdentifier: expectedBundleIdentifier)
            let attributes = Process()
            attributes.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
            attributes.arguments = ["-drs", "com.apple.quarantine", replacement.path]
            try attributes.run()
            attributes.waitUntilExit()
            guard attributes.terminationStatus == 0 else { throw UpdateError.message("Could not clear the update's quarantine attribute.") }

            try updaterScript.write(to: script, atomically: true, encoding: .utf8)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = [script.path, String(ProcessInfo.processInfo.processIdentifier),
                                 target.path, replacement.path, root.path]
            process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.currentDirectoryURL = work
            return process
        } catch {
            try? manager.removeItem(at: work)
            throw error
        }
    }
}
