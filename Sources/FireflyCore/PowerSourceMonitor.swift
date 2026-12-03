import Foundation
import Combine
import IOKit.ps
import notify

public struct PowerState: Equatable, Sendable {
    public var isOnACPower: Bool
    public var batteryLevel: Int?
    public var hasBattery: Bool

    public init(isOnACPower: Bool, batteryLevel: Int? = nil, hasBattery: Bool = false) {
        self.isOnACPower = isOnACPower
        self.batteryLevel = batteryLevel
        self.hasBattery = hasBattery
    }
}

@MainActor
public protocol PowerSourceProviding: AnyObject {
    var state: PowerState { get }
    var onChange: ((PowerState) -> Void)? { get set }
    func start()
    func stop()
}

@MainActor
public final class IOKitPowerSourceMonitor: ObservableObject, PowerSourceProviding {
    @Published public private(set) var state = PowerState(isOnACPower: true)
    public var onChange: ((PowerState) -> Void)?
    private var notificationTokens: [Int32] = []
    private var hasPublishedInitialState = false

    public init() {}

    public func start() {
        guard notificationTokens.isEmpty else { return }
        for name in [kIOPSNotifyPowerSource, kIOPSNotifyTimeRemaining] {
            var token: Int32 = 0
            let status = notify_register_dispatch(name, &token, .main) { [weak self] token in
                MainActor.assumeIsolated {
                    guard let self, self.notificationTokens.contains(token) else { return }
                    self.refresh()
                }
            }
            if status == NOTIFY_STATUS_OK { notificationTokens.append(token) }
        }
        refresh()
    }

    private func refresh() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() else { return }
        let sources = list as [CFTypeRef]
        let provider = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        var next = PowerState(isOnACPower: provider == nil || provider == kIOPMACPowerKey)
        for source in sources {
            guard let values = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  values[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            next.hasBattery = true
            if provider == nil { next.isOnACPower = values[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue }
            if let current = values[kIOPSCurrentCapacityKey] as? Int,
               let maximum = values[kIOPSMaxCapacityKey] as? Int, maximum > 0 {
                let percentage = Double(current) / Double(maximum) * 100
                next.batteryLevel = Int(min(100, max(0, percentage)).rounded())
            }
            break
        }
        guard !hasPublishedInitialState || next != state else { return }
        hasPublishedInitialState = true
        state = next
        onChange?(next)
    }

    public func stop() {
        for token in notificationTokens { notify_cancel(token) }
        notificationTokens.removeAll()
        hasPublishedInitialState = false
    }

    deinit {
        for token in notificationTokens { notify_cancel(token) }
    }
}
