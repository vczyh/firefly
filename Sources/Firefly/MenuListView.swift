import AppKit
import Combine
import FireflyCore
import SwiftUI

extension SessionManager {
    func start(whileRunning app: NSRunningApplication) throws {
        guard !app.isTerminated else { throw UpdateError.message("This application has quit.") }
        try start(mode: .whileAppRunning(bundleIdentifier: app.bundleIdentifier ?? "",
                                         appName: app.localizedName ?? "Application",
                                         pid: app.processIdentifier))
    }
}

@MainActor
final class MenuListViewModel: ObservableObject {
    @Published private(set) var mode: SessionMode?
    @Published private(set) var deadline: Date?
    @Published private(set) var runningApps: [NSRunningApplication] = []
    @Published private(set) var updateTag: String?

    init(session: SessionManager, updates: UpdateCoordinator) {
        session.$mode.removeDuplicates().assign(to: &$mode)
        session.$deadline.removeDuplicates().assign(to: &$deadline)
        updates.$state.map { [weak updates] _ in updates?.availableRelease?.tag_name }
            .removeDuplicates()
            .assign(to: &$updateTag)
        let workspace = NSWorkspace.shared
        workspace.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)
            .merge(with: workspace.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification))
            .map { _ in () }
            .prepend(())
            .map {
                workspace.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }
                    .sorted { ($0.localizedName ?? "").localizedStandardCompare($1.localizedName ?? "") == .orderedAscending }
            }
            .removeDuplicates()
            .assign(to: &$runningApps)
    }

    func status(now: Date = .now, calendar: Calendar = .current) -> String? {
        switch mode {
        case nil: return nil
        case .indefinite: return "Awake · Indefinitely"
        case .whileAppRunning(_, let name, _): return "Awake · While \(name) is running"
        case .duration, .until:
            guard let deadline else { return nil }
            let time = String(format: "%02d:%02d", calendar.component(.hour, from: deadline),
                              calendar.component(.minute, from: deadline))
            if calendar.isDate(deadline, inSameDayAs: now) { return "Awake · Until \(time)" }
            if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
               calendar.isDate(deadline, inSameDayAs: tomorrow) {
                return "Awake · Until Tomorrow \(time)"
            }
            return "Awake · Until \(deadline.formatted(date: .abbreviated, time: .omitted)) \(time)"
        }
    }
}

struct MenuListContent: View {
    @ObservedObject private var menu: MenuListViewModel
    private let session: SessionManager
    private let windows: WindowCoordinator
    @ObservedObject private var preferences: PreferencesStore

    init(model: FireflyAppModel) {
        menu = model.menuList
        windows = model.windows
        session = model.session
        preferences = model.preferences
    }

    var body: some View {
        if let status = menu.status() {
            Text(status).disabled(true)
            Button("End Current Session") { session.stop() }
            if menu.deadline != nil {
                Menu("Extend Session") {
                    ForEach([15, 30, 60], id: \.self) { minutes in
                        Button(minutes == 60 ? "+1 hour" : "+\(minutes) minutes") {
                            perform { try session.extend(by: Double(minutes * 60)) }
                        }
                    }
                }
            }
            Divider()
        }

        Text("Start New Session:").disabled(true)
        Button("Indefinitely") { start(.indefinite) }.keyboardShortcut("i")
        Menu("Minutes") {
            ForEach([5, 10, 15, 30, 45], id: \.self) { minutes in
                Button("\(minutes) minutes") { start(.duration(Double(minutes * 60))) }
            }
        }
        Menu("Hours") {
            ForEach([1, 2, 3, 4, 6, 8], id: \.self) { hours in
                Button(hours == 1 ? "1 hour" : "\(hours) hours") { start(.duration(Double(hours * 3600))) }
            }
        }
        Menu("Custom / Until") {
            ForEach([12, 18, 20, 22, 0], id: \.self) { hour in
                Button(String(format: "%02d:00", hour)) {
                    if let date = SessionManager.nextOccurrence(hour: hour, minute: 0, now: Date()) {
                        start(.until(date))
                    }
                }
            }
            Divider()
            Button("Custom Duration…") {
                windows.showSessionPicker(initialTab: .custom)
            }
            Button("Until Specific Time…") {
                windows.showSessionPicker(initialTab: .until)
            }
        }
        Menu("While App Is Running") {
            if menu.runningApps.isEmpty {
                Text("No Running Apps").disabled(true)
            }
            ForEach(menu.runningApps, id: \.processIdentifier) { app in
                let active = if case .whileAppRunning(_, _, let pid) = menu.mode { pid == app.processIdentifier } else { false }
                Toggle(app.localizedName ?? "Application", isOn: Binding(get: { active }, set: { enabled in
                    if enabled {
                        perform { try session.start(whileRunning: app) }
                    } else if active {
                        session.stop()
                    }
                }))
            }
        }

        Divider()
        Menu("Quick Settings") {
            Toggle("Allow Display Sleep", isOn: $preferences.allowDisplaySleep)
            Toggle("Show Countdown in Menu Bar", isOn: $preferences.showCountdownInMenuBar)
            Toggle("Auto-activate on AC Power", isOn: $preferences.autoActivateOnACPower)
            Toggle("Stop on Low Battery (\(preferences.lowBatteryThreshold)%)", isOn: $preferences.stopOnLowBattery)
            Divider()
            Button("Switch to Card Style") { preferences.menuBarStyle = .card }
        }
        Button("Settings…") {
            windows.showSettings()
        }.keyboardShortcut(",")

        Divider()
        Button(menu.updateTag.map { "Update Available (\($0))…" } ?? "Check for Updates…") {
            windows.showUpdatesCheckingIfNeeded()
        }
        Button("Quit Firefly") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }

    private func start(_ mode: SessionMode) { perform { try session.start(mode: mode) } }

    private func perform(_ action: () throws -> Void) {
        do { try action() }
        catch { windows.showError(error) }
    }
}
