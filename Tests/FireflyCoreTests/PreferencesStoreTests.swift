import Foundation
import Testing
@testable import FireflyCore

@MainActor
struct PreferencesStoreTests {
    @Test func defaultsInFreshSuite() throws {
        let suite = try DefaultsSuite()
        let store = PreferencesStore(defaults: suite.defaults)
        #expect(store.menuBarStyle == .card)
        #expect(!store.allowDisplaySleep)
        #expect(store.showCountdownInMenuBar)
        #expect(!store.activateOnLaunch)
        #expect(!store.autoActivateOnACPower)
        #expect(store.deactivateOnBatteryDisconnect)
        #expect(store.stopOnLowBattery)
        #expect(store.lowBatteryThreshold == 20)
        #expect(store.notificationsEnabled)
        #expect(store.autoCheckForUpdates)
        #expect(store.updateCheckIntervalHours == 24)
        #expect(!store.includePrereleases)
        #expect(store.skippedVersion == nil)
        #expect(store.lastUpdateCheckDate == nil)
        #expect(store.defaultSessionMinutes == 0)
    }

    @Test func changesPersistAcrossStoresAndOptionalValuesClear() throws {
        let suite = try DefaultsSuite()
        let first = PreferencesStore(defaults: suite.defaults)
        let date = Date(timeIntervalSince1970: 12345)
        first.allowDisplaySleep = true
        first.showCountdownInMenuBar = false
        first.activateOnLaunch = true
        first.autoActivateOnACPower = true
        first.deactivateOnBatteryDisconnect = false
        first.stopOnLowBattery = false
        first.lowBatteryThreshold = 33
        first.notificationsEnabled = false
        first.autoCheckForUpdates = false
        first.updateCheckIntervalHours = 6
        first.includePrereleases = true
        first.skippedVersion = "v2.0.0"
        first.lastUpdateCheckDate = date
        first.defaultSessionMinutes = 15

        let reopened = PreferencesStore(defaults: suite.defaults)
        #expect(reopened.allowDisplaySleep)
        #expect(!reopened.showCountdownInMenuBar)
        #expect(reopened.activateOnLaunch)
        #expect(reopened.autoActivateOnACPower)
        #expect(!reopened.deactivateOnBatteryDisconnect)
        #expect(!reopened.stopOnLowBattery)
        #expect(reopened.lowBatteryThreshold == 33)
        #expect(!reopened.notificationsEnabled)
        #expect(!reopened.autoCheckForUpdates)
        #expect(reopened.updateCheckIntervalHours == 6)
        #expect(reopened.includePrereleases)
        #expect(reopened.skippedVersion == "v2.0.0")
        #expect(reopened.lastUpdateCheckDate == date)
        #expect(reopened.defaultSessionMinutes == 15)
        reopened.skippedVersion = nil
        reopened.lastUpdateCheckDate = nil
        let cleared = PreferencesStore(defaults: suite.defaults)
        #expect(cleared.skippedVersion == nil)
        #expect(cleared.lastUpdateCheckDate == nil)
    }

    @Test func menuBarStylePersistsAcrossSwitches() throws {
        let suite = try DefaultsSuite()
        suite.defaults.set("unknown", forKey: "menuBarStyle")
        let store = PreferencesStore(defaults: suite.defaults)
        #expect(store.menuBarStyle == .card)
        for style in [MenuBarStyle.list, .card] {
            store.menuBarStyle = style
            #expect(suite.defaults.string(forKey: "menuBarStyle") == style.rawValue)
            #expect(PreferencesStore(defaults: suite.defaults).menuBarStyle == style)
        }
    }

    @Test func decodesPreferencesSavedBeforeMenuStyles() throws {
        let data = try JSONEncoder().encode(AppPreferences())
        var fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        fields.removeValue(forKey: "menuBarStyle")
        let legacy = try JSONSerialization.data(withJSONObject: fields)
        #expect(try JSONDecoder().decode(AppPreferences.self, from: legacy).menuBarStyle == .card)
    }

    @Test func clampsPersistedAndNewValues() throws {
        let suite = try DefaultsSuite()
        suite.defaults.set(99, forKey: "lowBatteryThreshold")
        let prefs = PreferencesStore(defaults: suite.defaults)
        #expect(prefs.lowBatteryThreshold == 50)
        prefs.lowBatteryThreshold = 80
        #expect(prefs.lowBatteryThreshold == 50)
        prefs.lowBatteryThreshold = -5
        prefs.updateCheckIntervalHours = 0
        prefs.defaultSessionMinutes = -1
        #expect(prefs.lowBatteryThreshold == 5)
        #expect(suite.defaults.integer(forKey: "lowBatteryThreshold") == 5)
        let reopened = PreferencesStore(defaults: suite.defaults)
        #expect(reopened.lowBatteryThreshold == 5)
        #expect(reopened.updateCheckIntervalHours == 1)
        #expect(reopened.defaultSessionMinutes == 0)
    }
}

