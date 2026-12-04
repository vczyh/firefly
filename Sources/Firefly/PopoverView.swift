import AppKit
import SwiftUI
import FireflyCore

struct PopoverView: View {
    @ObservedObject var session: SessionManager
    @ObservedObject var preferences: PreferencesStore
    @ObservedObject var updates: UpdateCoordinator
    let windows: WindowCoordinator
    @ObservedObject var menuList: MenuListViewModel
    var onVisibilityChange: (Bool) -> Void = { _ in }
    var onDismiss: () -> Void = {}
    @State private var tab = SessionTab.quick
    @State private var errorMessage: String?
    @State private var minutes = 45
    @State private var until = Date.now.addingTimeInterval(3600)
    @State private var popoverHost = WindowAccessor.Reference()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var awake: Bool { session.mode != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            header
            if let release = updates.availableRelease {
                updateNotice(release.tag_name)
            }
            Divider()
            VStack(spacing: 10) {
                FireflySegmentedControl(items: SessionTab.allCases, title: \.rawValue, selection: $tab)

                Group {
                    switch tab {
                    case .quick: quick
                    case .custom: CustomSessionPanel(minutes: $minutes, start: start)
                    case .until: UntilSessionPanel(time: $until, start: start)
                    case .app: AppSessionPanel(mode: session.mode, select: startApp, apps: menuList.runningApps)
                    }
                }
                .frame(height: SessionTab.panelHeight, alignment: .top)
            }
            if let errorMessage {
                FireflyErrorBanner(message: errorMessage) { self.errorMessage = nil }
            }
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 304)
        .fixedSize(horizontal: false, vertical: true)
        .background(WindowAccessor(reference: popoverHost).frame(width: 0, height: 0))
        .tint(FireflyTheme.gold)
        .onReceive(session.$lastStopReason.dropFirst()) { reason in
            if case .assertionFailed(let message) = reason { errorMessage = message }
        }
        .onAppear { onVisibilityChange(true) }
        .onDisappear { onVisibilityChange(false) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 11) {
                Button { perform { try session.toggleDefault() } } label: {
                    FireflyControlBadge(awake: awake, animate: true, size: 36)
                }
                .buttonStyle(.plain)
                .help(awake ? "End this session" : "Start your default session")
                .accessibilityLabel(awake ? "End session" : "Start default session")

                VStack(alignment: .leading, spacing: 1.5) {
                    if let remaining = session.remainingTime {
                        Text(SessionManager.formatRemainingTime(remaining))
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    } else {
                        Text(awake ? "Staying Awake" : "Firefly")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    Text(statusSubtitle)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(FireflyTheme.glassTextMuted)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Toggle("Keep Awake", isOn: Binding(
                    get: { awake },
                    set: { enabled in
                        guard enabled != awake else { return }
                        perform { try session.toggleDefault() }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(FireflyTheme.gold)
            }

            if awake && session.remainingTime != nil {
                VStack(spacing: 7) {
                    progressBar
                    HStack(spacing: 5) {
                        Text("Extend")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(FireflyTheme.glassTextMuted)
                        Spacer(minLength: 0)
                        ForEach([15, 30, 60], id: \.self) { amount in
                            Button {
                                perform { try session.extend(by: Double(amount * 60)) }
                            } label: {
                                Text(amount == 60 ? "+1h" : "+\(amount)m")
                                    .font(.system(size: 11, weight: .medium))
                                    .padding(.horizontal, 8)
                                    .frame(height: 22)
                                    .background(FireflyTheme.glassWell, in: Capsule())
                            }
                            .buttonStyle(FireflyInteractiveStyle(radius: 11))
                        }
                    }
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: awake)
    }

    private var progressBar: some View {
        GeometryReader { geo in
            let progress = sessionProgress
            ZStack(alignment: .leading) {
                Capsule().fill(FireflyTheme.segmentTrack)
                if progress > 0 {
                    Capsule()
                        .fill(LinearGradient(colors: [FireflyTheme.amber, FireflyTheme.gold],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(4, geo.size.width * progress))
                }
            }
        }
        .frame(height: 3.5)
    }

    private var sessionProgress: CGFloat {
        guard let remaining = session.remainingTime, let total = session.totalDuration, total > 0 else { return 0 }
        return CGFloat(min(1, max(0, remaining / total)))
    }

    private var statusSubtitle: String {
        switch session.mode {
        case nil: "Off"
        case .indefinite: "Indefinitely"
        case .duration(let seconds): "For " + durationText(max(1, Int((seconds / 60).rounded())))
        case .until(let date): "Until " + date.formatted(date: .omitted, time: .shortened)
        case .whileAppRunning(_, let name, _): "While \(name) runs"
        }
    }

    private func updateNotice(_ tagName: String) -> some View {
        Button {
            closeMenuBarWindow()
            DispatchQueue.main.async { windows.showUpdates() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(FireflyTheme.amberText)
                Text("Firefly \(tagName) available")
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("Update")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(FireflyTheme.amberText)
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(FireflyTheme.amber.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(FireflyInteractiveStyle(radius: 8))
    }

    private var quick: some View {
        Grid(horizontalSpacing: 7, verticalSpacing: 7) {
            ForEach([[15, 30, 60], [120, 240, 0]], id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { amount in
                        quickTile(amount)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func quickTile(_ minutes: Int) -> some View {
        let mode: SessionMode = minutes == 0 ? .indefinite : .duration(Double(minutes * 60))
        let selected = session.mode == mode
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button { start(mode) } label: {
            VStack(spacing: 1.5) {
                Text(minutes == 0 ? "∞" : durationText(minutes))
                    .font(.system(size: minutes == 0 ? 19 : 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(selected ? FireflyTheme.amberText : Color.primary)
                if minutes == 0 {
                    Text("Forever")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(selected ? FireflyTheme.amberText : FireflyTheme.glassTextMuted)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(selected ? FireflyTheme.glassWellSelected : FireflyTheme.glassWell, in: shape)
            .overlay {
                shape.strokeBorder(
                    selected ? FireflyTheme.glassWellSelectedStroke : FireflyTheme.glassWellStroke,
                    lineWidth: selected ? 0.75 : 0.5
                )
                .allowsHitTesting(false)
            }
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(FireflyTheme.amberText)
                        .padding(6)
                }
            }
        }
        .buttonStyle(FireflyInteractiveStyle(radius: 10))
        .accessibilityLabel(minutes == 0 ? "Indefinite session" : "\(minutes) minute session")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var footer: some View {
        HStack(spacing: 4) {
            Button {
                closeMenuBarWindow()
                preferences.menuBarStyle = .list
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(FireflyTheme.glassTextControl)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(FireflyInteractiveStyle(radius: 6))
            .help("Switch to List menu style")
            .accessibilityLabel("Switch to List menu style")

            Spacer(minLength: 0)

            footerLink("Updates", badge: updates.availableRelease != nil) {
                closeMenuBarWindow()
                DispatchQueue.main.async { windows.showUpdatesCheckingIfNeeded() }
            }
            footerLink("Settings…") {
                closeMenuBarWindow()
                DispatchQueue.main.async { windows.showSettings() }
            }
            footerLink("Quit") {
                NSApp.terminate(nil)
            }
        }
    }

    private func footerLink(_ title: String, badge: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if badge {
                    Circle().fill(FireflyTheme.gold).frame(width: 5, height: 5)
                }
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(FireflyTheme.glassTextControl)
            }
            .padding(.horizontal, 7)
            .frame(height: 24)
        }
        .buttonStyle(FireflyInteractiveStyle(radius: 6))
    }

    private func closeMenuBarWindow() {
        onVisibilityChange(false)
        onDismiss()
        let popoverWindow = popoverHost.window
        dismiss()
        if let popoverWindow, popoverWindow.isVisible {
            popoverWindow.orderOut(nil)
        }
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
