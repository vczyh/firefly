import SwiftUI
import FireflyCore

private enum SettingsSection: String, CaseIterable {
    case general = "General", power = "Power & Triggers", updates = "Updates"

    var icon: String {
        switch self {
        case .general: "gearshape.fill"
        case .power: "bolt.fill"
        case .updates: "arrow.down.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .general: FireflyTheme.gold
        case .power: .green
        case .updates: .blue
        }
    }

    var subtitle: String {
        switch self {
        case .general: "Choose how Firefly starts and shows your sessions."
        case .power: "Control what happens when your power source changes."
        case .updates: "Manage releases and how often Firefly checks for them."
        }
    }
}

private struct SettingRow<Control: View>: View {
    let title: String
    var note: String? = nil
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12, weight: .medium))
                if let note {
                    Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            control
        }.padding(.horizontal, 12).padding(.vertical, 6).frame(minHeight: 42)
    }
}

struct SettingsView: View {
    @ObservedObject var preferences: PreferencesStore
    @ObservedObject var updates: UpdateCoordinator
    let windows: WindowCoordinator
    @ObservedObject var notifications: NotificationService
    @StateObject private var login = LaunchAtLoginController()
    @State private var section = SettingsSection.general

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(section.rawValue).font(.system(size: 22, weight: .bold))
                    Text(section.subtitle).font(.callout).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 18).padding(.top, 16)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        switch section {
                        case .general: general
                        case .power: power
                        case .updates: updateSettings
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18).padding(.top, 2).padding(.bottom, 16)
                }.id(section)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(width: 580, height: 394)
        .tint(FireflyTheme.gold)
        .onAppear { Task { await notifications.refreshAuthorizationStatus() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            login.refresh()
            Task { await notifications.refreshAuthorizationStatus() }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 9) {
                FireflyEmblemView(awake: true, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Firefly").font(.system(size: 16, weight: .bold))
                    Text("v\(AppMetadata.currentVersion)").font(.caption2).foregroundStyle(.secondary)
                }
            }.padding(.leading, 6).padding(.bottom, 17)
            ForEach(SettingsSection.allCases, id: \.self) { item in
                Button { section = item } label: {
                    HStack(spacing: 9) {
                        Image(systemName: item.icon).font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white).shadow(color: .black.opacity(0.20), radius: 0.5, y: 0.5)
                            .frame(width: 23, height: 23)
                            .background(item.color.gradient, in: RoundedRectangle(cornerRadius: 6))
                        Text(item.rawValue).font(.system(size: 12, weight: section == item ? .semibold : .regular))
                        Spacer(minLength: 0)
                        if item == .updates, updates.availableRelease != nil {
                            Circle().fill(FireflyTheme.gold).frame(width: 6, height: 6).accessibilityLabel("Update available")
                        }
                    }
                    .padding(.horizontal, 7).frame(height: 34)
                    .background(section == item ? Color.primary.opacity(0.09) : .clear,
                                in: RoundedRectangle(cornerRadius: 8))
                }.buttonStyle(FireflyButtonStyle()).accessibilityAddTraits(section == item ? .isSelected : [])
            }
            Spacer()
        }.padding(.horizontal, 10).padding(.top, 18).frame(width: 176)
            .background(.regularMaterial)
    }

    private var rule: some View { Divider().padding(.leading, 12) }

    private func toggle(_ title: String, _ value: Binding<Bool>, note: String? = nil, enabled: Bool = true) -> some View {
        SettingRow(title: title, note: note) {
            Toggle(title, isOn: value).labelsHidden().toggleStyle(.switch).controlSize(.small).disabled(!enabled)
        }
    }

    private var showNotificationSettings: Bool {
        preferences.notificationsEnabled && notifications.isDeniedInSystemSettings
    }

    private var notificationsNote: String? {
        if !notifications.isBundled || showNotificationSettings { return notifications.statusNote }
        return "Notify when a session starts or ends."
    }

    private var general: some View {
        VStack(spacing: 12) {
            FireflyCard {
                VStack(spacing: 0) {
                    toggle("Launch at Login", Binding(get: { login.enabled }, set: { login.setEnabled($0) }),
                           note: login.statusNote, enabled: login.isBundled)
                    rule
                    toggle("Activate on Launch", $preferences.activateOnLaunch, note: "Start your default session when Firefly opens.")
                    rule
                    SettingRow(title: "Default Session") {
                        Picker("Default Session", selection: $preferences.defaultSessionMinutes) {
                            ForEach(Set([0, 15, 30, 60, 120, 240, preferences.defaultSessionMinutes]).sorted(), id: \.self) { value in
                                Text(value == 0 ? "Indefinite" : durationText(value)).tag(value)
                            }
                        }.labelsHidden().tint(FireflyTheme.amberText).fixedSize()
                    }
                }
            }
            FireflyCard {
                VStack(spacing: 0) {
                    SettingRow(title: "Menu Bar Style") {
                        Picker("Menu Bar Style", selection: $preferences.menuBarStyle) {
                            Text("Card").tag(MenuBarStyle.card)
                            Text("List").tag(MenuBarStyle.list)
                        }.labelsHidden().pickerStyle(.segmented).frame(width: 125)
                    }
                    rule
                    toggle("Show Countdown in Menu Bar", $preferences.showCountdownInMenuBar,
                           note: "Time remaining in a timed session.")
                    rule
                    SettingRow(title: "Session Notifications", note: notificationsNote) {
                        if showNotificationSettings {
                            Button("Open Settings") { notifications.openSystemSettings() }
                                .controlSize(.small).fixedSize()
                        }
                        Toggle("Session Notifications", isOn: $preferences.notificationsEnabled)
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                            .onChange(of: preferences.notificationsEnabled) { enabled in
                                if enabled { notifications.requestAuthorization() }
                            }
                    }
                }
            }
        }
    }

    private var power: some View {
        VStack(spacing: 12) {
            FireflyCard {
                toggle("Allow Display Sleep", $preferences.allowDisplaySleep,
                       note: "Let the screen sleep while your Mac stays awake.")
            }
            FireflyCard {
                VStack(spacing: 0) {
                    toggle("Auto-activate on AC Power", $preferences.autoActivateOnACPower)
                    rule
                    toggle("Stop AC Session When Unplugged", $preferences.deactivateOnBatteryDisconnect)
                        .disabled(!preferences.autoActivateOnACPower)
                        .opacity(preferences.autoActivateOnACPower ? 1 : 0.52)
                        .animation(.easeOut(duration: 0.16), value: preferences.autoActivateOnACPower)
                }
            }
            FireflyCard {
                VStack(spacing: 0) {
                    toggle("Stop on Low Battery", $preferences.stopOnLowBattery)
                    rule
                    SettingRow(title: "Battery Threshold") {
                        Slider(value: Binding(get: { Double(preferences.lowBatteryThreshold) },
                                              set: { preferences.lowBatteryThreshold = Int($0) }), in: 5...50, step: 5)
                            .frame(maxWidth: 140)
                            .accessibilityLabel("Low battery threshold").accessibilityValue("\(preferences.lowBatteryThreshold) percent")
                        Text("\(preferences.lowBatteryThreshold)%").font(.caption.weight(.semibold)).monospacedDigit()
                            .frame(width: 36, height: 21).background(FireflyTheme.amber.opacity(0.15), in: Capsule())
                    }.disabled(!preferences.stopOnLowBattery).opacity(preferences.stopOnLowBattery ? 1 : 0.52)
                }
            }
        }
    }

    private var updateSettings: some View {
        Group {
            FireflyCard(fill: FireflyTheme.amber.opacity(0.07), border: FireflyTheme.gold.opacity(0.28)) {
                HStack(spacing: 10) {
                    FireflyEmblemView(awake: true, size: 36)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Firefly \(AppMetadata.currentVersion)").font(.headline)
                        Text("Build \(AppMetadata.buildNumber)").font(.caption2).foregroundStyle(.secondary)
                        Text(updateBadge).font(.caption2.weight(.semibold)).foregroundStyle(badgeColor)
                            .padding(.horizontal, 7).padding(.vertical, 2).background(badgeColor.opacity(0.10), in: Capsule())
                    }
                    Spacer(minLength: 0)
                    FireflyPrimaryButton(title: "Check Now") {
                        windows.showUpdates()
                        Task { await updates.checkForUpdates(userInitiated: true) }
                    }.disabled(updates.isBusy)
                }.padding(11)
            }
            FireflyCard {
                VStack(spacing: 0) {
                    toggle("Automatically Check for Updates", $preferences.autoCheckForUpdates)
                    rule
                    SettingRow(title: "Check Interval") {
                        Picker("Check Interval", selection: $preferences.updateCheckIntervalHours) {
                            ForEach(Set([6, 24, 168, preferences.updateCheckIntervalHours]).sorted(), id: \.self) { hours in
                                Text(hours == 24 ? "Daily" : (hours == 168 ? "Weekly" : "Every \(hours) hours")).tag(hours)
                            }
                        }.labelsHidden().tint(FireflyTheme.amberText).fixedSize().disabled(!preferences.autoCheckForUpdates)
                    }
                    rule
                    toggle("Include Pre-releases", $preferences.includePrereleases)
                    rule
                    SettingRow(title: "Last Checked") {
                        if let date = preferences.lastUpdateCheckDate {
                            Text(date, style: .relative).font(.caption).foregroundStyle(.secondary).help(date.formatted())
                        } else { Text("Never").font(.caption).foregroundStyle(.secondary) }
                    }
                    if let skipped = preferences.skippedVersion {
                        rule
                        SettingRow(title: "Skipped Version", note: skipped) {
                            FireflySecondaryButton(title: "Clear") { preferences.skippedVersion = nil }.accessibilityLabel("Clear skipped version")
                        }
                    }
                }
            }
        }
    }

    private var badgeColor: Color {
        switch updates.state {
        case .failed: .red
        case .upToDate: .green
        case .idle: .secondary
        default: FireflyTheme.amberText
        }
    }

    private var updateBadge: String {
        switch updates.state {
        case .idle: "Ready to check"
        case .checking: "Checking…"
        case .upToDate: "Up to date"
        case .failed: "Update failed"
        case .readyToInstall: "Ready to install"
        case .downloading: "Downloading…"
        case .verifying: "Verifying…"
        case .installing: "Installing…"
        case .available: "Update available"
        }
    }
}
