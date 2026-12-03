import AppKit
import Combine
import UserNotifications

@MainActor
final class NotificationService: ObservableObject {
    let isBundled = Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @Published private(set) var statusNote: String?

    var isDeniedInSystemSettings: Bool { isBundled && authorizationStatus == .denied }

    func refreshAuthorizationStatus() async {
        guard isBundled else {
            statusNote = "Notifications require the packaged Firefly.app."
            return
        }
        authorizationStatus = await Self.currentAuthorizationStatus()
        statusNote = authorizationStatus == .denied
            ? "Notifications are turned off in System Settings → Notifications."
            : nil
    }

    private nonisolated static func currentAuthorizationStatus() async -> UNAuthorizationStatus {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                continuation.resume(returning: settings.authorizationStatus)
            }
        }
    }

    func requestAuthorization() {
        guard isBundled else { return }
        Task {
            do {
                _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            } catch {
                NSLog("Firefly notification authorization: %@", error.localizedDescription)
            }
            await refreshAuthorizationStatus()
        }
    }

    func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func send(title: String, body: String) {
        guard isBundled else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            do {
                guard try await center.requestAuthorization(options: [.alert, .sound]) else { return }
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = body
                try await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
            } catch {
                NSLog("Firefly notification: %@", error.localizedDescription)
            }
        }
    }
}
