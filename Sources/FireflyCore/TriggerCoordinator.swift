import Foundation

@MainActor
public final class TriggerCoordinator {
    private let preferences: PreferencesStore
    private let session: SessionManager
    private let monitor: PowerSourceProviding
    private var previous: PowerState?

    public init(preferences: PreferencesStore, session: SessionManager, monitor: PowerSourceProviding) {
        self.preferences = preferences
        self.session = session
        self.monitor = monitor
        monitor.onChange = { [weak self] in self?.handle($0) }
    }

    public func start() { monitor.start() }
    public func stop() {
        monitor.stop()
        previous = nil
    }

    public func handle(_ state: PowerState) {
        defer { previous = state }
        if state.isOnACPower, previous?.isOnACPower != true,
           preferences.autoActivateOnACPower, session.mode == nil {
            do { try session.start(mode: .indefinite, startedByACTrigger: true) }
            catch { session.stop(reason: .assertionFailed(error.localizedDescription)) }
        }
        if !state.isOnACPower, previous?.isOnACPower == true,
           preferences.deactivateOnBatteryDisconnect, session.startedByACTrigger {
            session.stop(reason: .powerDisconnected)
        }
        if !state.isOnACPower, preferences.stopOnLowBattery, session.mode != nil,
           let level = state.batteryLevel, level <= preferences.lowBatteryThreshold {
            session.stop(reason: .lowBattery(level))
        }
    }
}
