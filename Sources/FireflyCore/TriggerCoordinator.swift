import Combine
import Foundation

@MainActor
public final class TriggerCoordinator {
    private let preferences: PreferencesStore
    private let session: SessionManager
    private let monitor: PowerSourceProviding
    private var previous: PowerState?
    private var subscriptions = Set<AnyCancellable>()

    public init(preferences: PreferencesStore, session: SessionManager, monitor: PowerSourceProviding) {
        self.preferences = preferences
        self.session = session
        self.monitor = monitor
        monitor.onChange = { [weak self] in self?.handle($0) }
    }

    public func start() {
        guard subscriptions.isEmpty else { return }
        monitor.start()

        preferences.$autoActivateOnACPower.removeDuplicates().dropFirst()
            .sink { [weak self] enabled in
                guard let self, enabled else { return }
                startOnACPowerIfNeeded(monitor.state)
            }
            .store(in: &subscriptions)
        preferences.$stopOnLowBattery.removeDuplicates().dropFirst()
            .sink { [weak self] enabled in
                guard let self, enabled else { return }
                stopOnLowBatteryIfNeeded(monitor.state, threshold: preferences.lowBatteryThreshold)
            }
            .store(in: &subscriptions)
        preferences.$lowBatteryThreshold
            .map { min(50, max(5, $0)) }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] threshold in
                guard let self, preferences.stopOnLowBattery else { return }
                stopOnLowBatteryIfNeeded(monitor.state, threshold: threshold)
            }
            .store(in: &subscriptions)
    }

    public func stop() {
        subscriptions.removeAll()
        monitor.stop()
        previous = nil
    }

    public func handle(_ state: PowerState) {
        defer { previous = state }
        if previous?.isOnACPower != true, preferences.autoActivateOnACPower {
            startOnACPowerIfNeeded(state)
        }
        if !state.isOnACPower, previous?.isOnACPower == true,
           preferences.deactivateOnBatteryDisconnect, session.startedByACTrigger {
            session.stop(reason: .powerDisconnected)
        }
        if preferences.stopOnLowBattery {
            stopOnLowBatteryIfNeeded(state, threshold: preferences.lowBatteryThreshold)
        }
    }

    private func startOnACPowerIfNeeded(_ state: PowerState) {
        guard state.isOnACPower, session.mode == nil else { return }
        do { try session.start(mode: .indefinite, startedByACTrigger: true) }
        catch { session.stop(reason: .assertionFailed(error.localizedDescription)) }
    }

    private func stopOnLowBatteryIfNeeded(_ state: PowerState, threshold: Int) {
        if !state.isOnACPower, session.mode != nil, let level = state.batteryLevel, level <= threshold {
            session.stop(reason: .lowBattery(level))
        }
    }
}
