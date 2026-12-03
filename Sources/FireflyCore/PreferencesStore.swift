import Foundation
import Combine

@MainActor
public final class PreferencesStore: ObservableObject {
    private let defaults: UserDefaults
    @Published public var menuBarStyle: MenuBarStyle {
        didSet { defaults.set(menuBarStyle.rawValue, forKey: "menuBarStyle") }
    }
    @Published public var allowDisplaySleep: Bool {
        didSet {
            defaults.set(allowDisplaySleep, forKey: "allowDisplaySleep")
        }
    }
    @Published public var showCountdownInMenuBar: Bool {
        didSet {
            defaults.set(showCountdownInMenuBar, forKey: "showCountdownInMenuBar")
        }
    }
    @Published public var activateOnLaunch: Bool {
        didSet {
            defaults.set(activateOnLaunch, forKey: "activateOnLaunch")
        }
    }
    @Published public var autoActivateOnACPower: Bool {
        didSet {
            defaults.set(autoActivateOnACPower, forKey: "autoActivateOnACPower")
        }
    }
    @Published public var deactivateOnBatteryDisconnect: Bool {
        didSet {
            defaults.set(deactivateOnBatteryDisconnect, forKey: "deactivateOnBatteryDisconnect")
        }
    }
    @Published public var stopOnLowBattery: Bool {
        didSet {
            defaults.set(stopOnLowBattery, forKey: "stopOnLowBattery")
        }
    }
    @Published public var lowBatteryThreshold: Int {
        didSet {
            let normalized = min(50, max(5, lowBatteryThreshold))
            if lowBatteryThreshold != normalized { lowBatteryThreshold = normalized }
            defaults.set(lowBatteryThreshold, forKey: "lowBatteryThreshold")
        }
    }
    @Published public var notificationsEnabled: Bool {
        didSet {
            defaults.set(notificationsEnabled, forKey: "notificationsEnabled")
        }
    }
    @Published public var autoCheckForUpdates: Bool {
        didSet {
            defaults.set(autoCheckForUpdates, forKey: "autoCheckForUpdates")
        }
    }
    @Published public var updateCheckIntervalHours: Int {
        didSet {
            let normalized = max(1, updateCheckIntervalHours)
            if updateCheckIntervalHours != normalized { updateCheckIntervalHours = normalized }
            defaults.set(updateCheckIntervalHours, forKey: "updateCheckIntervalHours")
        }
    }
    @Published public var includePrereleases: Bool {
        didSet {
            defaults.set(includePrereleases, forKey: "includePrereleases")
        }
    }
    @Published public var skippedVersion: String? {
        didSet {
            defaults.set(skippedVersion, forKey: "skippedVersion")
        }
    }
    @Published public var lastUpdateCheckDate: Date? {
        didSet {
            defaults.set(lastUpdateCheckDate, forKey: "lastUpdateCheckDate")
        }
    }
    @Published public var defaultSessionMinutes: Int {
        didSet {
            let normalized = max(0, defaultSessionMinutes)
            if defaultSessionMinutes != normalized { defaultSessionMinutes = normalized }
            defaults.set(defaultSessionMinutes, forKey: "defaultSessionMinutes")
        }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let initial = AppPreferences()
        menuBarStyle = defaults.string(forKey: "menuBarStyle").flatMap(MenuBarStyle.init(rawValue:)) ?? initial.menuBarStyle
        allowDisplaySleep = defaults.object(forKey: "allowDisplaySleep") as? Bool ?? initial.allowDisplaySleep
        showCountdownInMenuBar = defaults.object(forKey: "showCountdownInMenuBar") as? Bool ?? initial.showCountdownInMenuBar
        activateOnLaunch = defaults.object(forKey: "activateOnLaunch") as? Bool ?? initial.activateOnLaunch
        autoActivateOnACPower = defaults.object(forKey: "autoActivateOnACPower") as? Bool ?? initial.autoActivateOnACPower
        deactivateOnBatteryDisconnect = defaults.object(forKey: "deactivateOnBatteryDisconnect") as? Bool ?? initial.deactivateOnBatteryDisconnect
        stopOnLowBattery = defaults.object(forKey: "stopOnLowBattery") as? Bool ?? initial.stopOnLowBattery
        lowBatteryThreshold = min(50, max(5, defaults.object(forKey: "lowBatteryThreshold") as? Int ?? initial.lowBatteryThreshold))
        notificationsEnabled = defaults.object(forKey: "notificationsEnabled") as? Bool ?? initial.notificationsEnabled
        autoCheckForUpdates = defaults.object(forKey: "autoCheckForUpdates") as? Bool ?? initial.autoCheckForUpdates
        updateCheckIntervalHours = max(1, defaults.object(forKey: "updateCheckIntervalHours") as? Int ?? initial.updateCheckIntervalHours)
        includePrereleases = defaults.object(forKey: "includePrereleases") as? Bool ?? initial.includePrereleases
        skippedVersion = defaults.object(forKey: "skippedVersion") as? String
        lastUpdateCheckDate = defaults.object(forKey: "lastUpdateCheckDate") as? Date
        defaultSessionMinutes = max(0, defaults.object(forKey: "defaultSessionMinutes") as? Int ?? initial.defaultSessionMinutes)
    }
}
