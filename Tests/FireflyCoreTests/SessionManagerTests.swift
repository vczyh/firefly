import Foundation
import IOKit.pwr_mgt
import Testing
@testable import FireflyCore

@MainActor
struct SessionManagerTests {
    @Test func indefiniteAndStopCallbacks() throws {
        let power = TestPower()
        let session = SessionManager(power: power)
        var starts: [SessionMode] = []
        var stops: [SessionStopReason] = []
        session.onSessionStarted = { starts.append($0) }
        session.onSessionEnded = { stops.append($0) }
        try session.toggleDefault()
        #expect(starts == [.indefinite])
        #expect(session.mode == .indefinite)
        #expect(power.allowDisplaySleep == false)
        try session.extend(by: 600)
        session.tick()
        #expect(session.deadline == nil)
        #expect(session.remainingTime == nil)
        try session.toggleDefault()
        session.stop()
        #expect(session.mode == nil)
        #expect(power.allowDisplaySleep == nil)
        #expect(stops == [.user])
    }

    @Test(arguments: [SessionMode.indefinite, .whileAppRunning(bundleIdentifier: "org.example.music", appName: "Music", pid: 42)])
    func switchingFromTimedToUntimedClearsCountdown(_ mode: SessionMode) throws {
        let now = Date(timeIntervalSince1970: 1000)
        let session = SessionManager(power: TestPower(), now: { now })
        try session.start(mode: .duration(3600))
        #expect(session.deadline == now.addingTimeInterval(3600))
        #expect(session.remainingTime == 3600)

        try session.start(mode: mode)
        #expect(session.mode == mode)
        #expect(session.deadline == nil)
        #expect(session.remainingTime == nil)
    }

    @Test func untilSessionUsesOneClockReadingAtStart() throws {
        var now = Date(timeIntervalSince1970: 1000)
        let deadline = now.addingTimeInterval(1)
        let session = SessionManager(power: TestPower(), now: {
            defer { now.addTimeInterval(1) }
            return now
        })
        try session.start(mode: .until(deadline))
        #expect(session.remainingTime == 1)
        session.tick()
        #expect(session.lastStopReason == .expired)
    }

    @Test func defaultDurationExtendAndExpireAtDeadline() throws {
        let suite = try DefaultsSuite()
        let prefs = PreferencesStore(defaults: suite.defaults)
        prefs.defaultSessionMinutes = 2
        var now = Date(timeIntervalSince1970: 1000)
        let power = TestPower()
        let session = SessionManager(power: power, preferences: prefs, now: { now })
        var stops: [SessionStopReason] = []
        session.onSessionEnded = { stops.append($0) }
        try session.toggleDefault()
        #expect(session.remainingTime == 120)
        now.addTimeInterval(30)
        try session.extend(by: 60)
        #expect(session.remainingTime == 150)
        #expect(session.mode == .duration(180))
        now.addTimeInterval(149)
        session.tick()
        #expect(session.remainingTime == 1)
        now.addTimeInterval(1)
        session.tick()
        session.tick()
        #expect(stops == [.expired])
        #expect(session.lastStopReason == .expired)
        #expect(session.deadline == nil)
        #expect(power.allowDisplaySleep == nil)
    }

    @Test(arguments: [0.0, -1.0, .infinity, .nan]) func invalidDurationsPreserveSession(_ seconds: Double) throws {
        let session = SessionManager(power: TestPower())
        try session.start(mode: .indefinite)
        #expect(throws: SessionError.invalidDuration) { try session.start(mode: .duration(seconds)) }
        #expect(throws: SessionError.invalidDuration) { try session.extend(by: seconds) }
        #expect(session.mode == .indefinite)
    }

    @Test func untilTimeRollsOverAndExtends() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        let today = try #require(calendar.date(from: DateComponents(year: 2025, month: 12, day: 31, hour: 22)))
        let tomorrow = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 9, minute: 15)))
        #expect(SessionManager.nextOccurrence(hour: 9, minute: 15, now: today, calendar: calendar) == tomorrow)
        #expect(SessionManager.nextOccurrence(hour: 23, minute: 0, now: today, calendar: calendar) == today.addingTimeInterval(3600))
        #expect(SessionManager.nextOccurrence(hour: 24, minute: 0, now: today, calendar: calendar) == nil)
        let session = SessionManager(power: TestPower(), now: { today })
        #expect(throws: SessionError.pastDeadline) { try session.start(mode: .until(today)) }
        try session.start(mode: .until(tomorrow))
        try session.extend(by: 900)
        #expect(session.mode == .until(tomorrow.addingTimeInterval(900)))
        #expect(session.deadline == tomorrow.addingTimeInterval(900))
    }

    @Test func onlySelectedProcessTerminationEndsSession() throws {
        let session = SessionManager(power: TestPower())
        let mode = SessionMode.whileAppRunning(bundleIdentifier: "org.example.music", appName: "Music", pid: 42)
        try session.start(mode: mode)
        session.terminated(pid: 43)
        #expect(session.mode == mode)
        session.terminated(pid: 42)
        #expect(session.mode == nil)
        #expect(session.lastStopReason == .applicationExited("Music"))
    }

    @Test func livePreferenceChangePreservesSystemAssertion() throws {
        let suite = try DefaultsSuite()
        let prefs = PreferencesStore(defaults: suite.defaults)
        var events: [String] = []
        var nextID: IOPMAssertionID = 0
        let power = PowerAssertionController(create: { type in
            nextID += 1
            events.append(type)
            return nextID
        }, relinquish: { events.append("release \($0)") })
        let session = SessionManager(power: power, preferences: prefs)
        let display = kIOPMAssertionTypePreventUserIdleDisplaySleep
        let idleSystem = kIOPMAssertionTypePreventUserIdleSystemSleep
        let system = kIOPMAssertionTypePreventSystemSleep

        try session.start(mode: .indefinite)
        #expect(power.currentAssertionTypes == [idleSystem, system, display])

        prefs.allowDisplaySleep = true
        #expect(session.allowDisplaySleep)
        #expect(power.currentAssertionTypes == [idleSystem, system])

        session.allowDisplaySleep = false
        #expect(!prefs.allowDisplaySleep)
        #expect(power.currentAssertionTypes == [idleSystem, system, display])

        session.stop()
        #expect(power.currentAssertionTypes.isEmpty)
        #expect(events == [idleSystem, system, display, "release 3", display, "release 1", "release 2", "release 4"])
    }

    @Test func failedSwitchEndsSessionAndReleasesOldAssertion() throws {
        let suite = try DefaultsSuite()
        let prefs = PreferencesStore(defaults: suite.defaults)
        prefs.allowDisplaySleep = true
        var nextID: IOPMAssertionID = 0
        var released: [IOPMAssertionID] = []
        let power = PowerAssertionController(create: { type in
            if type == kIOPMAssertionTypePreventUserIdleDisplaySleep { throw UpdateError.message("unavailable") }
            nextID += 1
            return nextID
        }, relinquish: { released.append($0) })
        let session = SessionManager(power: power, preferences: prefs)
        try session.start(mode: .indefinite)
        session.allowDisplaySleep = false
        #expect(session.mode == nil)
        #expect(session.lastStopReason == .assertionFailed("unavailable"))
        #expect(released == [1, 2])
    }

    @Test func partialActivationFailureRollsBackCreatedAssertion() {
        var nextID: IOPMAssertionID = 6
        var released: [IOPMAssertionID] = []
        let power = PowerAssertionController(create: { type in
            if type == kIOPMAssertionTypePreventUserIdleDisplaySleep { throw UpdateError.message("display failed") }
            nextID += 1
            return nextID
        }, relinquish: { released.append($0) })
        let session = SessionManager(power: power)
        #expect(throws: Error.self) { try session.start(mode: .indefinite) }
        #expect(session.mode == nil)
        #expect(session.lastStopReason == nil)
        #expect(power.currentAssertionTypes.isEmpty)
        #expect(released == [7, 8])
    }

    @Test func countdownFormatting() {
        for (seconds, expected): (Double, String) in [(-1, "0s"), (.infinity, "0s"), (0.1, "1s"),
                                                     (59, "59s"), (59.1, "01:00"), (3599, "59:59"),
                                                     (3600, "1:00:00"), (3661, "1:01:01")] {
            #expect(SessionManager.formatRemainingTime(seconds) == expected)
        }
    }
}

