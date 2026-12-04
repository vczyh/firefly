import Combine
import Foundation
import Testing
@testable import Firefly
import FireflyCore

@MainActor
struct MenuListViewModelTests {
    @Test(arguments: [false, true])
    func ticksLeaveListUnchangedAndExtensionUpdatesStatus(until: Bool) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        var now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 31,
                                                                 hour: 23, minute: 45)))
        let session = SessionManager(power: TestPower(), now: { now })
        let suite = try DefaultsSuite()
        let updates = UpdateCoordinator(preferences: PreferencesStore(defaults: suite.defaults))
        let menu = MenuListViewModel(session: session, updates: updates)
        let deadline = now.addingTimeInterval(600)
        try session.start(mode: until ? .until(deadline) : .duration(600))

        var changes = 0
        let subscription = menu.objectWillChange.sink { changes += 1 }
        defer { subscription.cancel() }
        for _ in 0..<5 {
            now.addTimeInterval(1)
            session.tick()
            #expect(menu.status(now: now, calendar: calendar) == "Awake · Until 23:55")
        }
        #expect(session.remainingTime == 595)
        #expect(changes == 0)

        try session.extend(by: 900)
        #expect(changes > 0)
        #expect(menu.deadline == deadline.addingTimeInterval(900))
        #expect(menu.status(now: now, calendar: calendar) == "Awake · Until Tomorrow 00:10")
    }

    @Test func menuBarCountdownDefersWidthChangesWhilePopoverIsOpen() throws {
        var now = Date(timeIntervalSince1970: 1_700_000_000)
        let suite = try DefaultsSuite()
        let prefs = PreferencesStore(defaults: suite.defaults)
        prefs.showCountdownInMenuBar = true
        let session = SessionManager(power: TestPower(), preferences: prefs, now: { now })
        let model = FireflyAppModel(preferences: prefs, session: session)

        // Starting a timed session while the popover is open should not expand the status item yet.
        model.setPopoverOpen(true)
        try session.start(mode: .duration(900))
        #expect(model.menuBarCountdown == nil)

        // Closing the popover immediately publishes the live countdown.
        model.setPopoverOpen(false)
        #expect(model.menuBarCountdown == "15:00")

        // While open, same-width ticks still update, but width-changing transitions defer until close.
        model.setPopoverOpen(true)
        now.addTimeInterval(1)
        session.tick()
        #expect(model.menuBarCountdown == "14:59")

        try session.start(mode: .duration(3600))
        #expect(model.menuBarCountdown == "14:59")

        session.stop()
        #expect(model.menuBarCountdown == "14:59")

        model.setPopoverOpen(false)
        #expect(model.menuBarCountdown == nil)
    }
}
