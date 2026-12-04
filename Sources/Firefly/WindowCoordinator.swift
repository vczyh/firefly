import AppKit
import SwiftUI
import FireflyCore

/// Resolve the window from the popover's content, even if SwiftUI rehosts it.
struct WindowAccessor: NSViewRepresentable {
    @MainActor final class Reference {
        fileprivate weak var view: NSView?
        var window: NSWindow? { view?.window }
    }

    let reference: Reference

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        reference.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

@MainActor
final class WindowCoordinator {
    let preferences: PreferencesStore
    let updates: UpdateCoordinator
    private let session: SessionManager
    private let notifications: NotificationService
    private let settingsNavigation = SettingsNavigation()
    private var pickerWindow: NSWindowController?
    private var settingsWindow: NSWindowController?

    init(preferences: PreferencesStore, updates: UpdateCoordinator, session: SessionManager, notifications: NotificationService) {
        self.preferences = preferences
        self.updates = updates
        self.session = session
        self.notifications = notifications
    }

    func showSettings(section: SettingsSection? = nil) {
        if let section {
            settingsNavigation.section = section
        }
        if settingsWindow == nil {
            settingsWindow = makeWindow(title: "Firefly Settings", fullSizeContent: true, view: SettingsView(
                preferences: preferences, updates: updates, notifications: notifications, navigation: settingsNavigation
            ))
        }
        show(settingsWindow)
    }

    func showSessionPicker(initialTab: SessionPickerTab) {
        pickerWindow?.close()
        let picker = SessionPickerView(tab: initialTab) { [weak self] mode in
            guard let self else { return }
            do {
                try session.start(mode: mode)
                pickerWindow?.close()
            } catch { showError(error) }
        }
        pickerWindow = makeWindow(title: "Start New Session", view: picker)
        pickerWindow?.window?.level = .floating
        show(pickerWindow)
    }

    func showUpdatesCheckingIfNeeded() {
        showUpdates()
        if updates.availableRelease == nil && !updates.isBusy {
            Task { await updates.checkForUpdates(userInitiated: true) }
        }
    }

    func showUpdates() {
        showSettings(section: .updates)
    }

    private func makeWindow<V: View>(title: String, fullSizeContent: Bool = false, view: V) -> NSWindowController {
        let host = NSHostingController(rootView: view)
        let contentSize = host.view.fittingSize
        // These fixed-size views already include space for the traffic lights.
        if fullSizeContent { host.sizingOptions = [] }
        let window = NSWindow(contentViewController: host)
        window.title = title
        window.styleMask = [.titled, .closable, .miniaturizable]
        if fullSizeContent {
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.titlebarSeparatorStyle = .none
            window.setFrame(NSRect(origin: .zero, size: contentSize), display: false)
        } else {
            window.setContentSize(contentSize)
        }
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.layoutIfNeeded()
        window.center()
        return NSWindowController(window: window)
    }

    private func show(_ controller: NSWindowController?) {
        guard let controller, let window = controller.window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        if !window.isVisible {
            window.layoutIfNeeded()
            window.center()
        }
        controller.showWindow(nil)
        window.orderFrontRegardless()
        activate()
        window.makeKeyAndOrderFront(nil)
        // Menu dismissal can return focus to the previous app after the action ends.
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window, window.isVisible else { return }
            if !NSApp.isActive || !window.isKeyWindow {
                self.activate()
                window.orderFrontRegardless()
                window.makeKeyAndOrderFront(nil)
            }
        }
    }

    func showError(_ error: Error) {
        activate()
        NSAlert(error: error).runModal()
    }

    private func activate() {
        NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        NSApp.activate(ignoringOtherApps: true)
        if #available(macOS 14.0, *) {
            NSApp.activate()
        }
    }
}
