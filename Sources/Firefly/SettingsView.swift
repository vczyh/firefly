import AppKit
import SwiftUI
import FireflyCore

enum SettingsSection: String, CaseIterable {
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
        case .updates: "Manage releases and install Firefly updates."
        }
    }
}

@MainActor
final class SettingsNavigation: ObservableObject {
    @Published var section = SettingsSection.general
}

private struct SettingRow<Control: View>: View {
    let title: String
    var note: String? = nil
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2.5) {
                Text(title).font(.system(size: 12.5, weight: .medium))
                if let note {
                    Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            control
        }.padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 44)
    }
}

struct SettingsView: View {
    @ObservedObject var preferences: PreferencesStore
    @ObservedObject var updates: UpdateCoordinator
    @ObservedObject var notifications: NotificationService
    @ObservedObject var navigation: SettingsNavigation
    @StateObject private var login = LaunchAtLoginController()
    private let installability = UpdateInstaller.evaluateInstallability(bundleURL: Bundle.main.bundleURL)

    private var section: SettingsSection { navigation.section }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider().ignoresSafeArea(.all, edges: .top)
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(section.rawValue).font(.system(size: 21, weight: .bold))
                    Text(section.subtitle).font(.callout).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 20).padding(.top, 26)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        switch section {
                        case .general: general
                        case .power: power
                        case .updates: updateSettings
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.top, 2).padding(.bottom, 18)
                }.id(section)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .ignoresSafeArea(.all, edges: .top)
        }
        .frame(width: 602, height: 436)
        .background(Color(nsColor: .windowBackgroundColor), ignoresSafeAreaEdges: .all)
        .tint(FireflyTheme.gold)
        .onAppear { Task { await notifications.refreshAuthorizationStatus() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            login.refresh()
            Task { await notifications.refreshAuthorizationStatus() }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 9) {
                FireflyControlBadge(awake: true, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Firefly").font(.system(size: 15, weight: .bold))
                    Text("v\(AppMetadata.currentVersion)").font(.caption2).foregroundStyle(.secondary)
                }
            }.padding(.leading, 6).padding(.bottom, 16)
            ForEach(SettingsSection.allCases, id: \.self) { item in
                Button { navigation.section = item } label: {
                    HStack(spacing: 9) {
                        Image(systemName: item.icon).font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white).shadow(color: .black.opacity(0.18), radius: 0.5, y: 0.5)
                            .frame(width: 22, height: 22)
                            .background(item.color.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        Text(item.rawValue)
                            .font(.system(size: 12.5, weight: section == item ? .semibold : .regular))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if item == .updates, updates.availableRelease != nil {
                            Circle().fill(FireflyTheme.gold).frame(width: 6, height: 6).accessibilityLabel("Update available")
                        }
                    }
                    .padding(.horizontal, 8).frame(height: 33)
                    .background(section == item ? Color.primary.opacity(0.085) : .clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }.buttonStyle(FireflyInteractiveStyle(radius: 8)).accessibilityAddTraits(section == item ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.horizontal, 10).padding(.top, 44).frame(width: 194).frame(maxHeight: .infinity)
        .background(.regularMaterial, ignoresSafeAreaEdges: .all)
        .ignoresSafeArea(.all, edges: .top)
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
                        }.labelsHidden().fixedSize()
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
                                .buttonStyle(.bordered).controlSize(.small).fixedSize()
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
                            .frame(width: 36, height: 21).background(FireflyTheme.amber.opacity(0.16), in: Capsule())
                            .foregroundStyle(FireflyTheme.amberText)
                    }.disabled(!preferences.stopOnLowBattery).opacity(preferences.stopOnLowBattery ? 1 : 0.52)
                }
            }
        }
    }

    private var updateSettings: some View {
        VStack(spacing: 12) {
            updateOverviewCard
            FireflyCard {
                VStack(spacing: 0) {
                    toggle("Automatically Check for Updates", $preferences.autoCheckForUpdates)
                    rule
                    SettingRow(title: "Check Interval") {
                        Picker("Check Interval", selection: $preferences.updateCheckIntervalHours) {
                            ForEach(Set([6, 24, 168, preferences.updateCheckIntervalHours]).sorted(), id: \.self) { hours in
                                Text(hours == 24 ? "Daily" : (hours == 168 ? "Weekly" : "Every \(hours) hours")).tag(hours)
                            }
                        }.labelsHidden().fixedSize().disabled(!preferences.autoCheckForUpdates)
                    }
                    rule
                    toggle("Include Pre-releases", $preferences.includePrereleases)
                    rule
                    SettingRow(title: "Repository") {
                        Text(AppMetadata.githubRepository)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    rule
                    SettingRow(title: "Last Checked") {
                        if let date = preferences.lastUpdateCheckDate {
                            Text(date, style: .relative).font(.caption).foregroundStyle(.secondary).help(date.formatted())
                        } else { Text("Never").font(.caption).foregroundStyle(.secondary) }
                    }
                    if let skipped = preferences.skippedVersion {
                        rule
                        SettingRow(title: "Skipped Version", note: skipped) {
                            Button("Clear") { preferences.skippedVersion = nil }
                                .buttonStyle(.bordered).controlSize(.small)
                                .accessibilityLabel("Clear skipped version")
                        }
                    }
                }
            }
        }
    }

    private var updateOverviewCard: some View {
        FireflyCard {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 12) {
                    FireflyControlBadge(awake: true, size: 38)
                    VStack(alignment: .leading, spacing: 3) {
                        if let release = updates.availableRelease {
                            Text("Firefly \(release.tag_name) Available").font(.headline)
                            HStack(spacing: 5) {
                                versionPill(AppMetadata.currentVersion, highlight: false)
                                Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                                versionPill(release.tag_name, highlight: true)
                                if let date = release.publishedAt {
                                    Text("· \(date.formatted(date: .abbreviated, time: .omitted))")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        } else {
                            Text("Firefly \(AppMetadata.currentVersion)").font(.headline)
                            HStack(spacing: 6) {
                                Text("Build \(AppMetadata.buildNumber)").font(.caption2).foregroundStyle(.secondary)
                                HStack(spacing: 4) {
                                    if case .checking = updates.state {
                                        ProgressView().controlSize(.mini)
                                    }
                                    Text(updateBadge)
                                }
                                .font(.caption2.weight(.semibold)).foregroundStyle(badgeColor)
                                .padding(.horizontal, 7).frame(height: 18)
                                .background(badgeColor.opacity(0.12), in: Capsule())
                            }
                        }
                    }
                    Spacer(minLength: 0)
                    if updates.availableRelease == nil {
                        FireflyPrimaryButton(title: "Check Now") {
                            Task { await updates.checkForUpdates(userInitiated: true) }
                        }.disabled(updates.isBusy)
                    }
                }

                updateProgress

                if let release = updates.availableRelease {
                    let releases = updates.availableReleases.isEmpty ? [release] : updates.availableReleases
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("What's New").font(.system(size: 12, weight: .semibold))
                            Spacer(minLength: 0)
                            if releases.count > 1 {
                                Text("\(releases.count) versions")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        ScrollView {
                            if releases.count > 1 {
                                VStack(alignment: .leading, spacing: 10) {
                                    ForEach(Array(releases.enumerated()), id: \.element.tag_name) { index, item in
                                        if index > 0 { Divider() }
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(spacing: 6) {
                                                Text(item.tag_name)
                                                    .font(.system(size: 11.5, weight: .semibold))
                                                    .monospacedDigit()
                                                    .foregroundStyle(index == 0 ? FireflyTheme.amberText : .primary)
                                                if item.prerelease {
                                                    Text("Pre-release")
                                                        .font(.system(size: 9.5, weight: .semibold))
                                                        .foregroundStyle(.secondary)
                                                        .padding(.horizontal, 5).padding(.vertical, 1)
                                                        .background(FireflyTheme.controlFill, in: Capsule())
                                                }
                                                Spacer(minLength: 0)
                                                if let date = item.publishedAt {
                                                    Text(date.formatted(date: .abbreviated, time: .omitted))
                                                        .font(.caption2)
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                            Text(releaseNotes(item, stripFooter: true))
                                                .font(.system(size: 12))
                                                .foregroundStyle(.primary)
                                                .lineSpacing(3.5)
                                                .textSelection(.enabled)
                                                .tint(FireflyTheme.amberText)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                    }
                                }
                                .padding(.trailing, 4)
                            } else {
                                Text(releaseNotes(release, stripFooter: false))
                                    .font(.system(size: 12))
                                    .foregroundStyle(.primary)
                                    .lineSpacing(3.5)
                                    .textSelection(.enabled)
                                    .tint(FireflyTheme.amberText)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .frame(maxHeight: releases.count > 1 ? 168 : 120)
                    }

                    Divider()

                    Label(installability.explanation, systemImage: "info.circle")
                        .labelStyle(.titleAndIcon).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 8) {
                        Button("Skip Version") { updates.skipVersion(release.tag_name) }
                            .buttonStyle(.bordered).controlSize(.small)
                            .disabled(updates.isBusy)
                        Link(destination: release.html_url) {
                            Label("GitHub", systemImage: "arrow.up.right.square")
                                .font(.system(size: 11.5)).foregroundStyle(.secondary)
                                .padding(.horizontal, 6).frame(height: 24)
                        }
                        .buttonStyle(FireflyInteractiveStyle(radius: 6))
                        .help("View release on GitHub")
                        Spacer(minLength: 0)
                        if case .readyToInstall(let app, _) = updates.state {
                            let reveal = { NSWorkspace.shared.activateFileViewerSelecting([app]) }
                            if case .supported(let target) = installability {
                                Button("Reveal", action: reveal).buttonStyle(.bordered).controlSize(.small)
                                FireflyPrimaryButton(title: "Install & Relaunch") {
                                    updates.installAndRelaunch(stagedAppURL: app, targetAppURL: target)
                                }
                            } else {
                                FireflyPrimaryButton(title: "Reveal in Finder", action: reveal)
                            }
                        } else {
                            let title = if case .supported = installability { "Download & Install" } else { "Download Update" }
                            FireflyPrimaryButton(title: title) {
                                Task { await updates.downloadAndStage(release: release) }
                            }.disabled(updates.isBusy)
                        }
                    }
                }
            }.padding(12)
        }
    }

    @ViewBuilder private var updateProgress: some View {
        switch updates.state {
        case .downloading(_, let value):
            VStack(spacing: 5) {
                HStack {
                    Text("Downloading update…")
                    Spacer()
                    Text(value, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                }.font(.caption.weight(.medium))
                ProgressView(value: value).tint(FireflyTheme.gold)
                    .animation(.linear(duration: 0.15), value: value)
            }
        case .verifying, .installing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(updates.statusMessage).font(.caption).foregroundStyle(.secondary)
            }
        case .readyToInstall:
            Label("Ready to install", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
        case .failed(let message):
            FireflyErrorBanner(message: message)
        default: EmptyView()
        }
    }

    private func versionPill(_ text: String, highlight: Bool) -> some View {
        Text(text).font(.caption2.weight(.semibold)).monospacedDigit()
            .foregroundStyle(highlight ? FireflyTheme.amberText : Color.secondary)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(highlight ? FireflyTheme.amber.opacity(0.16) : FireflyTheme.controlFill, in: Capsule())
    }

    private func releaseNotes(_ release: ReleaseInfo, stripFooter: Bool) -> AttributedString {
        let notes = release.formattedNotes(stripFullChangelogFooter: stripFooter)
        return (try? AttributedString(markdown: notes, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(notes)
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
