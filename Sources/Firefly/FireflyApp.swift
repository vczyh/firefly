import AppKit
import Combine
import FireflyCore
import SwiftUI

@main
struct FireflyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        FireflyMenuScenes(model: appDelegate.model)
    }
}

struct FireflyMenuScenes: Scene {
    let model: FireflyAppModel
    @ObservedObject private var style: MenuStyleStore

    init(model: FireflyAppModel) {
        self.model = model
        style = model.menuStyle
    }

    var body: some Scene {
        MenuBarExtra(isInserted: .constant(style.menuBarStyle == .card)) {
            PopoverView(session: model.session, preferences: model.preferences, updates: model.updates,
                        windows: model.windows, menuList: model.menuList,
                        onVisibilityChange: { model.setPopoverOpen($0) })
        } label: {
            FireflyMenuLabel(model: model)
        }
        .menuBarExtraStyle(.window)

        MenuBarExtra(isInserted: .constant(style.menuBarStyle == .list)) {
            MenuListContent(model: model)
        } label: {
            FireflyMenuLabel(model: model)
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
final class MenuStyleStore: ObservableObject {
    @Published private(set) var menuBarStyle: MenuBarStyle

    init(preferences: PreferencesStore) {
        menuBarStyle = preferences.menuBarStyle
        preferences.$menuBarStyle.removeDuplicates().assign(to: &$menuBarStyle)
    }
}

@MainActor
final class FireflyAppModel: ObservableObject {
    let preferences: PreferencesStore
    let monitor = IOKitPowerSourceMonitor()
    let session: SessionManager
    let updates: UpdateCoordinator
    let triggers: TriggerCoordinator
    let windows: WindowCoordinator
    let notifications = NotificationService()

    @Published private(set) var isAwake = false
    @Published private(set) var menuBarCountdown: String?
    @Published private(set) var updateTag: String?

    let menuStyle: MenuStyleStore
    let menuList: MenuListViewModel
    private var isPopoverOpen = false
    private var latestMenuBarCountdown: String?
    private var countdownSubscription: AnyCancellable?

    init(preferences: PreferencesStore = PreferencesStore(),
         session: SessionManager? = nil) {
        menuStyle = MenuStyleStore(preferences: preferences)
        self.preferences = preferences
        self.session = session ?? SessionManager(preferences: preferences)
        updates = UpdateCoordinator(preferences: preferences)
        triggers = TriggerCoordinator(preferences: preferences, session: self.session, monitor: monitor)
        windows = WindowCoordinator(preferences: preferences, updates: updates, session: self.session, notifications: notifications)

        menuList = MenuListViewModel(session: self.session, updates: updates)
        self.session.$mode.map { $0 != nil }.removeDuplicates().assign(to: &$isAwake)
        countdownSubscription = self.session.$remainingTime.combineLatest(preferences.$showCountdownInMenuBar)
            .map { remaining, show in show ? remaining.map(SessionManager.formatRemainingTime) : nil }
            .removeDuplicates()
            .sink { [weak self] next in
                guard let self else { return }
                latestMenuBarCountdown = next
                if !isPopoverOpen || menuBarCountdown?.count == next?.count {
                    if menuBarCountdown != next { menuBarCountdown = next }
                }
            }
        menuList.$updateTag.assign(to: &$updateTag)
    }

    func setPopoverOpen(_ open: Bool) {
        guard isPopoverOpen != open else { return }
        isPopoverOpen = open
        if !open, menuBarCountdown != latestMenuBarCountdown {
            menuBarCountdown = latestMenuBarCountdown
        }
    }
}

private struct FireflyMenuLabel: View {
    @ObservedObject var model: FireflyAppModel

    var body: some View {
        HStack(spacing: 4) {
            Image(nsImage: model.isAwake ? FireflyMenuIcon.awake : FireflyMenuIcon.resting)
                .renderingMode(.template)
            if let countdown = model.menuBarCountdown {
                Text(countdown).monospacedDigit()
            }
        }
        .help(model.updateTag.map { "Firefly — update available: \($0)" } ?? "Firefly — click for controls")
    }
}
