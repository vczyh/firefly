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
}

