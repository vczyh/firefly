import AppKit
import SwiftUI
import FireflyCore

struct PopoverView: View {
    @ObservedObject var session: SessionManager
    @ObservedObject var preferences: PreferencesStore
    @ObservedObject var updates: UpdateCoordinator
    @ObservedObject var monitor: IOKitPowerSourceMonitor
    let windows: WindowCoordinator
    @ObservedObject var menuList: MenuListViewModel
    private let tabPanelHeight: CGFloat = 132
    @State private var tab = SessionTab.quick
    @State private var errorMessage: String?
    @State private var minutes = 45
    @State private var until = Date.now.addingTimeInterval(3600)
    @Namespace private var selection
    @State private var popoverHost = WindowAccessor.Reference()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var awake: Bool { session.mode != nil }
    private var light: Color { awake ? FireflyTheme.amber : FireflyTheme.moon }

    var body: some View {
        VStack(spacing: 12) {
            if let release = updates.availableRelease {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle.fill")
                    Text("Firefly \(release.tag_name) available").lineLimit(1)
                    Spacer(minLength: 2)
                    Button {
                        closeMenuBarWindow()
                        DispatchQueue.main.async { windows.showUpdates() }
                    } label: {
                        Text("Update").fontWeight(.semibold).padding(.horizontal, 9).frame(height: 22)
                            .background(FireflyTheme.amber.opacity(0.20), in: Capsule())
                    }.buttonStyle(FireflyButtonStyle(radius: 20))
                }
                .font(.caption).foregroundStyle(FireflyTheme.amberText)
                .padding(.leading, 10).padding(.trailing, 3).padding(.vertical, 3)
                .background(FireflyTheme.amber.opacity(0.09), in: Capsule())
            }
            hero
            VStack(spacing: 9) {
                switcher
                Group {
                    switch tab {
                    case .quick: quick
                    case .custom: CustomSessionPanel(minutes: $minutes, start: start)
                    case .until: UntilSessionPanel(time: $until, start: start)
                    case .app: AppSessionPanel(mode: session.mode, select: startApp, apps: menuList.runningApps)
                    }
                }
                .frame(height: tabPanelHeight, alignment: .top)
            }
            statusStrip
            if let errorMessage {
                FireflyErrorBanner(message: errorMessage) { self.errorMessage = nil }
            }
            footer
        }
        .padding(14).frame(width: 336).fixedSize(horizontal: false, vertical: true)
        .background(.ultraThinMaterial)
        .background(WindowAccessor(reference: popoverHost).frame(width: 0, height: 0))
        .tint(FireflyTheme.amberText)
        .onReceive(session.$lastStopReason.dropFirst()) { reason in
            if case .assertionFailed(let message) = reason { errorMessage = message }
        }
    }

    private var hero: some View {
        FireflyCard(radius: 16, fill: light.opacity(0.075), border: (awake ? FireflyTheme.gold : FireflyTheme.moonText).opacity(0.38)) {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    FireflyEmblemView(awake: awake, animate: true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(awake ? "Staying Awake" : "Mac Can Sleep").font(.system(size: 16, weight: .bold))
                        if let remaining = session.remainingTime {
                            Text(SessionManager.formatRemainingTime(remaining))
                                .font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit()
                        }
                        Text(modeDescription).font(.system(size: 11)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Button { perform { try session.toggleDefault() } } label: {
                        Image(systemName: "power").font(.system(size: 17, weight: .semibold))
                            .frame(width: 40, height: 40)
                            .foregroundStyle(awake ? FireflyTheme.ink : FireflyTheme.moonText)
                            .background {
                                if awake { Circle().fill(FireflyTheme.amber.gradient) }
                                else { Circle().fill(.thinMaterial) }
                            }
                            .overlay { Circle().strokeBorder(light.opacity(0.45), lineWidth: 0.65) }
                    }
                    .buttonStyle(FireflyButtonStyle(radius: 20))
                    .shadow(color: light.opacity(awake ? 0.27 : 0.08), radius: 6)
                    .help(awake ? "End this session" : "Start your default session")
                    .accessibilityLabel(awake ? "End session" : "Start default session")
                }
                .padding(13).frame(minHeight: 82)
                .background {
                    ZStack {
                        RadialGradient(colors: [light.opacity(0.28), .clear], center: UnitPoint(x: 0.13, y: 0.47),
                                       startRadius: 0, endRadius: 115)
                        FireflyHorizon(awake: awake)
                    }
                }
                if awake && session.remainingTime != nil {
                    Divider()
                    HStack(spacing: 4) {
                        Text("Extend").font(.caption).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        ForEach([15, 30, 60], id: \.self) { amount in
                            Button {
                                perform { try session.extend(by: Double(amount * 60)) }
                            } label: {
                                Text(amount == 60 ? "+1h" : "+\(amount)m").font(.caption.weight(.medium))
                                    .padding(.horizontal, 6).frame(height: 22)
                                    .background(FireflyTheme.amber.opacity(0.12), in: Capsule())
                            }.buttonStyle(FireflyButtonStyle(radius: 11))
                        }
                    }.padding(.horizontal, 9).padding(.vertical, 6)
                        .transition(.opacity)
                }
            }.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: awake)
    }

    private var modeDescription: String {
        switch session.mode {
        case nil: "Click to keep your Mac awake"
        case .indefinite: "Indefinitely"
        case .duration(let seconds): "For " + durationText(max(1, Int((seconds / 60).rounded())))
        case .until(let date): "Until " + date.formatted(date: .omitted, time: .shortened)
        case .whileAppRunning(_, let name, _): "While \(name) is running"
        }
    }

    private var switcher: some View {
        HStack(spacing: 1) {
            ForEach(SessionTab.allCases, id: \.self) { item in
                Button {
                    tab = item
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: item.icon).font(.system(size: 10, weight: .medium))
                        Text(item.rawValue).font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(tab == item ? Color.primary : Color.secondary)
                    .frame(maxWidth: .infinity).frame(height: 26)
                    .background {
                        if tab == item {
                            Capsule().fill(Color(nsColor: .controlBackgroundColor))
                                .shadow(color: .black.opacity(0.10), radius: 1.5, y: 0.5)
                                .matchedGeometryEffect(id: "selection", in: selection)
                        }
                    }
                }.buttonStyle(FireflyButtonStyle(radius: 13))
                    .accessibilityAddTraits(tab == item ? .isSelected : [])
            }
        }.padding(3).background(Color.primary.opacity(0.065), in: Capsule())
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: tab)
    }

    private var quick: some View {
        Grid(horizontalSpacing: 7, verticalSpacing: 8) {
            ForEach([[15, 30, 60], [120, 240, 0]], id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { amount in
                        let mode: SessionMode = amount == 0 ? .indefinite : .duration(Double(amount * 60))
                        let selected = session.mode == mode
                        Button { start(mode) } label: {
                            FireflyCard(radius: 10, fill: selected ? FireflyTheme.amber.opacity(0.17) : FireflyTheme.card,
                                        border: selected ? FireflyTheme.gold.opacity(0.8) : FireflyTheme.edge) {
                                HStack(spacing: 3) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(amount == 0 ? "∞" : durationText(amount))
                                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                                        Text(amount == 0 ? "Forever" : (amount < 60 ? "min" : (amount == 60 ? "hour" : "hours")))
                                            .font(.system(size: 10)).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill").font(.caption)
                                            .foregroundStyle(FireflyTheme.amberText)
                                    }
                                }.padding(.horizontal, 11).frame(maxWidth: .infinity).frame(height: 62)
                            }
                        }.buttonStyle(FireflyButtonStyle(radius: 10))
                            .accessibilityLabel(amount == 0 ? "Indefinite session" : "\(amount) minute session")
                            .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
        }
    }

    private var statusStrip: some View {
        FireflyCard(radius: 10) {
            HStack(spacing: 6) {
                let state = monitor.state
                let level = state.batteryLevel ?? 100
                let symbol = level > 87 ? 100 : level > 62 ? 75 : level > 37 ? 50 : level > 12 ? 25 : 0
                Image(systemName: state.isOnACPower ? "bolt.fill" : "battery.\(symbol)percent")
                    .foregroundStyle(state.isOnACPower || level > 35 ? Color.green : (level > 15 ? FireflyTheme.amberText : .red))
                Text(state.isOnACPower ? "AC Power" : ("Battery" + (state.batteryLevel.map { " · \($0)%" } ?? "")))
                    .font(.system(size: 11, weight: .medium))
                Spacer(minLength: 2)
                displayChip
            }.padding(.leading, 11).padding(.trailing, 6).padding(.vertical, 5)
        }
    }

    private var displayChip: some View {
        let sleep = preferences.allowDisplaySleep
        return Button { preferences.allowDisplaySleep.toggle() } label: {
            HStack(spacing: 4) {
                Image(systemName: sleep ? "moon.zzz.fill" : "sun.max.fill")
                    .foregroundStyle(sleep ? FireflyTheme.moonText : FireflyTheme.amberText)
                Text(sleep ? "Display Sleep" : "Display Awake")
            }.font(.system(size: 10, weight: .medium))
                .padding(.horizontal, 7).frame(height: 22)
                .background(Color.primary.opacity(0.055), in: Capsule())
        }.buttonStyle(FireflyButtonStyle(radius: 11))
            .help(sleep ? "Click to keep the display on during sessions" : "Click to allow display sleep during sessions")
            .accessibilityLabel("Allow display sleep during sessions").accessibilityValue(sleep ? "On" : "Off")
    }

    private var footer: some View {
        VStack(spacing: 5) {
            Divider()
            HStack(spacing: 2) {
                Text("v\(AppMetadata.currentVersion)").font(.caption2).foregroundStyle(.secondary)
                Spacer(minLength: 1)
                Button {
                    closeMenuBarWindow()
                    preferences.menuBarStyle = .list
                } label: {
                    Image(systemName: "list.bullet").frame(width: 23, height: 23)
                        .foregroundStyle(.secondary)
                }.buttonStyle(FireflyButtonStyle(radius: 5))
                    .help("Switch to List menu style").accessibilityLabel("Switch to List menu style")
                footerButton("Updates", "arrow.down.circle", action: {
                    closeMenuBarWindow()
                    DispatchQueue.main.async { windows.showUpdatesCheckingIfNeeded() }
                })
                footerButton("Settings", "gearshape") {
                    closeMenuBarWindow()
                    DispatchQueue.main.async { windows.showSettings() }
                }
                footerButton("Quit", "power") { NSApp.terminate(nil) }
            }
        }
    }

    private func closeMenuBarWindow() {
        let popoverWindow = popoverHost.window
        dismiss()
        if let popoverWindow, popoverWindow.isVisible {
            popoverWindow.close()
        }
    }

    private func footerButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .overlay(alignment: .topTrailing) {
                        if title == "Updates", updates.availableRelease != nil {
                            Circle().fill(FireflyTheme.gold).frame(width: 5, height: 5).offset(x: 2, y: -1)
                        }
                    }
                Text(title)
            }.font(.system(size: 10.5, weight: .medium)).foregroundStyle(.secondary)
                .padding(.horizontal, 5).frame(height: 23)
        }.buttonStyle(FireflyButtonStyle(radius: 5))
    }

    private func start(_ mode: SessionMode) { perform { try session.start(mode: mode) } }

    private func startApp(_ app: NSRunningApplication) {
        if case .whileAppRunning(_, _, let pid) = session.mode, pid == app.processIdentifier {
            session.stop()
            errorMessage = nil
        } else {
            perform { try session.start(whileRunning: app) }
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }
}
