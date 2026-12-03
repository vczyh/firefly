import Foundation

public enum AppMetadata {
    public static let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
    public static let buildNumber = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    public static let bundleIdentifier = Bundle.main.bundleIdentifier ?? "com.vczyh.Firefly"
    public static let githubRepository = "vczyh/firefly"
}

public enum MenuBarStyle: String, Codable, CaseIterable, Sendable {
    case card, list
}

// Preferences encoded before menu styles were introduced used the card popover.
private extension KeyedDecodingContainer {
    func decode(_ type: MenuBarStyle.Type, forKey key: Key) throws -> MenuBarStyle {
        try decodeIfPresent(type, forKey: key) ?? .card
    }
}

/// Persisted defaults, also usable by previews and migrations without a store.
public struct AppPreferences: Codable, Equatable, Sendable {
    public var menuBarStyle: MenuBarStyle = .card
    public var allowDisplaySleep = false
    public var showCountdownInMenuBar = true
    public var activateOnLaunch = false
    public var autoActivateOnACPower = false
    public var deactivateOnBatteryDisconnect = true
    public var stopOnLowBattery = true
    public var lowBatteryThreshold = 20
    public var notificationsEnabled = true
    public var autoCheckForUpdates = true
    public var updateCheckIntervalHours = 24
    public var includePrereleases = false
    public var skippedVersion: String?
    public var lastUpdateCheckDate: Date?
    public var defaultSessionMinutes = 0

    public init() {}
}
