import AppKit
import Combine
import FireflyCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = FireflyAppModel()
    private var cardMenuBar: CardMenuBarController?
    private var deadlineObservation: AnyCancellable?
    private var countdown: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        cardMenuBar = CardMenuBarController(model: model)
        model.session.onSessionStarted = { [weak model] _ in
            guard let model, model.preferences.notificationsEnabled else { return }
            model.notifications.send(title: "Firefly is awake", body: "Your Mac will stay awake for this session.")
        }
        model.session.onSessionEnded = { [weak model] reason in
            guard let model, model.preferences.notificationsEnabled else { return }
            model.notifications.send(title: "Firefly is resting", body: Self.message(for: reason))
        }
        deadlineObservation = model.session.$deadline.map { $0 != nil }.removeDuplicates()
            .sink { [weak self] timed in
                guard let self else { return }
                if timed {
                    countdown = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
                        .sink { [weak self] _ in self?.model.session.tick() }
                } else {
                    countdown = nil
                }
            }
        if model.preferences.activateOnLaunch {
            do { try model.session.toggleDefault() }
            catch { model.windows.showError(error) }
        }
        model.triggers.start()
        model.updates.startScheduler()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(applicationExited(_:)),
            name: NSWorkspace.didTerminateApplicationNotification, object: nil
        )
    }

    @objc private func applicationExited(_ notification: Notification) {
        if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
            model.session.terminated(pid: app.processIdentifier)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        cardMenuBar?.teardown()
        cardMenuBar = nil
        deadlineObservation = nil
        countdown = nil
        model.triggers.stop()
        model.updates.applicationWillTerminate()
        model.session.onSessionEnded = nil
        model.session.stop()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    private static func message(for reason: SessionStopReason) -> String {
        switch reason {
        case .user: "The session was stopped."
        case .expired: "Your timed session has finished."
        case .applicationExited(let name): "\(name) has quit."
        case .lowBattery(let level): "Stopped to protect the battery (\(level)% remaining)."
        case .powerDisconnected: "AC power was disconnected."
        case .assertionFailed(let message): "Unable to keep your Mac awake: \(message)"
        }
    }
}
