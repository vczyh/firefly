import Foundation
import Combine
import ServiceManagement

@MainActor
public final class LaunchAtLoginController: ObservableObject {
    @Published public private(set) var enabled = false
    @Published public private(set) var statusNote: String?
    public let isBundled: Bool

    public init(bundleURL: URL = Bundle.main.bundleURL) {
        isBundled = bundleURL.pathExtension == "app"
        refresh()
    }

    public func refresh() {
        guard isBundled else {
            statusNote = "Launch at Login requires the packaged Firefly.app."
            return
        }
        let status = SMAppService.mainApp.status
        enabled = status == .enabled || status == .requiresApproval
        statusNote = status == .requiresApproval
            ? "Allow Firefly in System Settings → General → Login Items." : nil
    }

    public func setEnabled(_ value: Bool) {
        guard isBundled else { refresh(); return }
        do {
            if value { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            refresh()
        } catch {
            refresh()
            statusNote = error.localizedDescription
        }
    }
}
