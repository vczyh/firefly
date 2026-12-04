import Foundation
import Combine

public enum SessionMode: Equatable, Sendable {
    case indefinite
    case duration(TimeInterval)
    case until(Date)
    case whileAppRunning(bundleIdentifier: String, appName: String, pid: pid_t)
}

public enum SessionStopReason: Equatable, Sendable {
    case user
    case expired
    case applicationExited(String)
    case lowBattery(Int)
    case powerDisconnected
    case assertionFailed(String)
}

public enum SessionError: LocalizedError {
    case invalidDuration
    case pastDeadline

    public var errorDescription: String? {
        switch self {
        case .invalidDuration: "Choose a positive, finite duration."
        case .pastDeadline: "Choose a time in the future."
        }
    }
}

@MainActor
public final class SessionManager: ObservableObject {
    @Published public private(set) var mode: SessionMode?
    @Published public private(set) var remainingTime: TimeInterval?
    @Published public private(set) var totalDuration: TimeInterval?
    @Published public private(set) var deadline: Date?
    @Published public private(set) var startedByACTrigger = false
    @Published public private(set) var lastStopReason: SessionStopReason?
    @Published public var allowDisplaySleep: Bool {
        didSet {
            guard oldValue != allowDisplaySleep else { return }
            if !applyingPreference, preferences?.allowDisplaySleep != allowDisplaySleep {
                preferences?.allowDisplaySleep = allowDisplaySleep
            }
            if mode != nil {
                do { try power.activate(allowDisplaySleep: allowDisplaySleep) }
                catch { stop(reason: .assertionFailed(error.localizedDescription)) }
            }
        }
    }
    public var onSessionEnded: ((SessionStopReason) -> Void)?
    public var onSessionStarted: ((SessionMode) -> Void)?
    private let power: PowerAssertionControlling
    private let now: () -> Date
    private let preferences: PreferencesStore?
    private var applyingPreference = false
    private var subscription: AnyCancellable?

    public init(
        power: PowerAssertionControlling = PowerAssertionController(),
        preferences: PreferencesStore? = nil,
        now: @escaping () -> Date = Date.init
    ) {
        self.power = power
        self.preferences = preferences
        self.now = now
        allowDisplaySleep = preferences?.allowDisplaySleep ?? false
        subscription = preferences?.$allowDisplaySleep.sink { [weak self] value in
            guard let self, self.allowDisplaySleep != value else { return }
            // @Published delivers the new value before the store commits it.
            self.applyingPreference = true
            self.allowDisplaySleep = value
            self.applyingPreference = false
        }
    }

    public func start(mode: SessionMode, startedByACTrigger: Bool = false) throws {
        let currentTime = now()
        let nextDeadline: Date?
        switch mode {
        case .duration(let seconds):
            guard seconds.isFinite, seconds > 0 else { throw SessionError.invalidDuration }
            nextDeadline = currentTime.addingTimeInterval(seconds)
        case .until(let date):
            guard date > currentTime else { throw SessionError.pastDeadline }
            nextDeadline = date
        default:
            nextDeadline = nil
        }
        do { try power.activate(allowDisplaySleep: allowDisplaySleep) }
        catch {
            stop(reason: .assertionFailed(error.localizedDescription))
            throw error
        }
        self.mode = mode
        deadline = nextDeadline
        totalDuration = nextDeadline.map { max(1, $0.timeIntervalSince(currentTime)) }
        self.startedByACTrigger = startedByACTrigger
        lastStopReason = nil
        updateRemainingTime(at: currentTime)
        if self.mode != nil { onSessionStarted?(mode) }
    }

    public func stop(reason: SessionStopReason = .user) {
        let wasActive = mode != nil
        power.release()
        mode = nil
        deadline = nil
        remainingTime = nil
        totalDuration = nil
        startedByACTrigger = false
        if wasActive {
            lastStopReason = reason
            onSessionEnded?(reason)
        }
    }

    public func toggleDefault() throws {
        if mode != nil {
            stop()
        } else {
            let minutes = preferences?.defaultSessionMinutes ?? 0
            try start(mode: minutes == 0 ? .indefinite : .duration(Double(minutes) * 60))
        }
    }

    public func extend(by interval: TimeInterval) throws {
        guard interval.isFinite, interval > 0 else { throw SessionError.invalidDuration }
        guard let deadline else { return }
        let extended = deadline.addingTimeInterval(interval)
        self.deadline = extended
        if let totalDuration { self.totalDuration = totalDuration + interval }
        switch mode {
        case .until: mode = .until(extended)
        case .duration(let seconds): mode = .duration(seconds + interval)
        default: break
        }
        tick()
    }

    public func tick() {
        updateRemainingTime(at: now())
    }

    private func updateRemainingTime(at currentTime: Date) {
        if let deadline {
            remainingTime = max(0, deadline.timeIntervalSince(currentTime))
            if remainingTime == 0 { stop(reason: .expired) }
        } else if remainingTime != nil {
            remainingTime = nil
        }
    }

    public func terminated(pid: pid_t) {
        if case .whileAppRunning(_, let name, let target) = mode, target == pid {
            stop(reason: .applicationExited(name))
        }
    }

    public static func nextOccurrence(hour: Int, minute: Int, now: Date, calendar: Calendar = .current) -> Date? {
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return calendar.nextDate(after: now, matching: DateComponents(hour: hour, minute: minute), matchingPolicy: .nextTime)
    }

    public static func formatRemainingTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite else { return "0s" }
        let value = Int(min(Double(Int.max / 2), max(0, ceil(seconds))))
        if value >= 3600 {
            return String(format: "%ld:%02ld:%02ld", value / 3600, value / 60 % 60, value % 60)
        }
        if value >= 60 { return String(format: "%02ld:%02ld", value / 60, value % 60) }
        return "\(value)s"
    }
}
