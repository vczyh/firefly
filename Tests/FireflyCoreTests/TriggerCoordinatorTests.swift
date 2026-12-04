import Testing
@testable import FireflyCore

@MainActor
private final class Monitor: PowerSourceProviding {
    var state = PowerState(isOnACPower: false, batteryLevel: 75, hasBattery: true)
    var onChange: ((PowerState) -> Void)?
    func start() { onChange?(state) }
    func stop() {}
    func update(ac: Bool, level: Int) {
        state = PowerState(isOnACPower: ac, batteryLevel: level, hasBattery: true)
        onChange?(state)
    }
}

@MainActor
struct TriggerCoordinatorTests {
    private let suite: DefaultsSuite
    private let prefs: PreferencesStore
    private let monitor = Monitor()
    private let session = SessionManager(power: TestPower())
    private let triggers: TriggerCoordinator

    init() throws {
        suite = try DefaultsSuite()
        prefs = PreferencesStore(defaults: suite.defaults)
        prefs.autoActivateOnACPower = true
        triggers = TriggerCoordinator(preferences: prefs, session: session, monitor: monitor)
        triggers.start()
    }

    @Test func connectStartsAndDisconnectStopsACSession() {
        #expect(session.mode == nil)
        monitor.update(ac: true, level: 75)
        #expect(session.mode == .indefinite)
        #expect(session.startedByACTrigger)
        monitor.update(ac: false, level: 74)
        #expect(session.mode == nil)
        #expect(session.lastStopReason == .powerDisconnected)
    }

    @Test func disconnectPreservesManualReplacement() throws {
        monitor.update(ac: true, level: 80)
        try session.start(mode: .duration(600))
        monitor.update(ac: false, level: 80)
        #expect(session.mode == .duration(600))
        #expect(!session.startedByACTrigger)
    }

    @Test func unchangedACDoesNotRestartAfterManualStop() {
        monitor.update(ac: true, level: 80)
        session.stop()
        monitor.update(ac: true, level: 81)
        #expect(session.mode == nil)
    }

    @Test func reassigningEnabledACTriggerPreservesManualStop() {
        monitor.update(ac: true, level: 80)
        #expect(session.mode == .indefinite)
        session.stop()

        prefs.autoActivateOnACPower = true
        #expect(session.mode == nil)
        prefs.autoActivateOnACPower = false
        #expect(session.mode == nil)
        prefs.autoActivateOnACPower = true
        #expect(session.mode == .indefinite)
        #expect(session.startedByACTrigger)
    }

    @Test func batteryThresholdStopsActiveSessionOnlyOnBattery() throws {
        try session.start(mode: .indefinite)
        monitor.update(ac: true, level: 5)
        #expect(session.mode == .indefinite)
        monitor.update(ac: false, level: 21)
        #expect(session.mode == .indefinite)
        monitor.update(ac: false, level: 20)
        #expect(session.mode == nil)
        #expect(session.lastStopReason == .lowBattery(20))
    }

    @Test func respectsDisabledTriggers() throws {
        prefs.autoActivateOnACPower = false
        monitor.update(ac: true, level: 50)
        #expect(session.mode == nil)
        try session.start(mode: .indefinite, startedByACTrigger: true)
        prefs.deactivateOnBatteryDisconnect = false
        prefs.stopOnLowBattery = false
        monitor.update(ac: false, level: 4)
        #expect(session.mode == .indefinite)
    }

    @Test func enablingACTriggerStartsImmediatelyAndRespectsManualStop() {
        prefs.autoActivateOnACPower = false
        monitor.update(ac: true, level: 80)
        #expect(session.mode == nil)

        prefs.autoActivateOnACPower = true
        #expect(session.mode == .indefinite)
        #expect(session.startedByACTrigger)
        session.stop()
        monitor.update(ac: true, level: 81)
        #expect(session.mode == nil)

        prefs.autoActivateOnACPower = false
        prefs.autoActivateOnACPower = true
        #expect(session.mode == .indefinite)
        #expect(session.startedByACTrigger)
    }

    @Test func enablingLowBatteryStopEvaluatesCurrentLevel() throws {
        prefs.stopOnLowBattery = false
        prefs.lowBatteryThreshold = 20
        monitor.update(ac: false, level: 18)
        try session.start(mode: .indefinite)

        prefs.stopOnLowBattery = true
        #expect(session.mode == nil)
        #expect(session.lastStopReason == .lowBattery(18))
    }

    @Test func raisingThresholdEvaluatesCurrentLevel() throws {
        prefs.lowBatteryThreshold = 15
        prefs.stopOnLowBattery = true
        try session.start(mode: .indefinite)
        monitor.update(ac: false, level: 18)
        #expect(session.mode == .indefinite)

        prefs.lowBatteryThreshold = 20
        #expect(session.mode == nil)
        #expect(session.lastStopReason == .lowBattery(18))
    }

    @Test func lowBatteryPreferenceChangesPreserveSessionOnAC() throws {
        prefs.stopOnLowBattery = false
        prefs.lowBatteryThreshold = 20
        try session.start(mode: .duration(600))
        monitor.update(ac: true, level: 18)

        prefs.stopOnLowBattery = true
        #expect(session.mode == .duration(600))
        prefs.lowBatteryThreshold = 15
        prefs.lowBatteryThreshold = 20
        #expect(session.mode == .duration(600))
    }

    @Test func stoppedCoordinatorIgnoresACPreference() {
        prefs.autoActivateOnACPower = false
        monitor.update(ac: true, level: 80)
        triggers.stop()
        prefs.autoActivateOnACPower = true
        #expect(session.mode == nil)
    }

    @Test func stoppedCoordinatorIgnoresLowBatteryPreferences() throws {
        prefs.stopOnLowBattery = false
        prefs.lowBatteryThreshold = 20
        monitor.update(ac: false, level: 18)
        try session.start(mode: .indefinite)
        triggers.stop()

        prefs.stopOnLowBattery = true
        #expect(session.mode == .indefinite)
        prefs.lowBatteryThreshold = 15
        prefs.lowBatteryThreshold = 20
        #expect(session.mode == .indefinite)
    }
}

