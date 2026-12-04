import AppKit
import Combine
import FireflyCore
import SwiftUI

@MainActor
private final class GlassMenuPanel: NSPanel {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

@MainActor
private final class IntrinsicHostingView<Content: View>: NSHostingView<Content> {
    var onIntrinsicSizeChange: ((CGSize) -> Void)?
    private var lastReportedSize: CGSize = .zero

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let size = self.fittingSize
            guard size.width > 0, size.height > 0,
                  abs(size.width - self.lastReportedSize.width) > 0.5
                    || abs(size.height - self.lastReportedSize.height) > 0.5 else { return }
            self.lastReportedSize = size
            self.onIntrinsicSizeChange?(size)
        }
    }
}

@available(macOS 26.0, *)
private final class AdaptiveGlassView: NSGlassEffectView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        style = .regular
        cornerRadius = 20
        applyTint()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyTint()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyTint()
    }

    private func applyTint() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        tintColor = isDark
            ? NSColor(srgbRed: 0.055, green: 0.060, blue: 0.075, alpha: 0.46)
            : NSColor(srgbRed: 0.980, green: 0.985, blue: 1.000, alpha: 0.34)
    }
}

@MainActor
final class CardMenuBarController: NSObject, NSWindowDelegate {
    private let model: FireflyAppModel
    private var statusItem: NSStatusItem?
    private var panel: GlassMenuPanel?
    private var hostingView: IntrinsicHostingView<PopoverView>?
    private var subscriptions: Set<AnyCancellable> = []
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var lastOpenDate = Date.distantPast
    private var lastCloseDate = Date.distantPast
    private var anchoredOriginX: CGFloat = 0
    private var anchoredTopY: CGFloat = 0

    init(model: FireflyAppModel) {
        self.model = model
        super.init()
        observeModel()
    }

    func teardown() {
        closePanel()
        removeStatusItem()
        subscriptions.removeAll()
    }

    private func observeModel() {
        model.menuStyle.$menuBarStyle
            .sink { [weak self] style in
                guard let self else { return }
                if style == .card {
                    self.installStatusItemIfNeeded()
                    self.updateStatusButton(
                        isAwake: self.model.isAwake,
                        countdown: self.model.menuBarCountdown,
                        updateTag: self.model.updateTag
                    )
                } else {
                    self.closePanel()
                    self.removeStatusItem()
                }
            }
            .store(in: &subscriptions)

        Publishers.CombineLatest3(model.$isAwake, model.$menuBarCountdown, model.$updateTag)
            .sink { [weak self] isAwake, countdown, updateTag in
                self?.updateStatusButton(isAwake: isAwake, countdown: countdown, updateTag: updateTag)
            }
            .store(in: &subscriptions)
    }

    private func installStatusItemIfNeeded() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "FireflyCardStatusItem"
        item.isVisible = true
        if let button = item.button {
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(togglePanel)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item
    }

    private func removeStatusItem() {
        guard let statusItem else { return }
        NSStatusBar.system.removeStatusItem(statusItem)
        self.statusItem = nil
    }

    private func updateStatusButton(isAwake: Bool, countdown: String?, updateTag: String?) {
        guard let button = statusItem?.button else { return }
        button.image = isAwake ? FireflyMenuIcon.awake : FireflyMenuIcon.resting
        if let countdown {
            let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            button.attributedTitle = NSAttributedString(
                string: " " + countdown,
                attributes: [.font: font]
            )
        } else {
            button.title = ""
        }
        button.toolTip = updateTag.map { "Firefly — update available: \($0)" } ?? "Firefly — click for controls"
    }

    @objc private func togglePanel() {
        if let panel, panel.isVisible {
            closePanel()
        } else if Date().timeIntervalSince(lastCloseDate) > 0.15 {
            openPanel()
        }
    }

    private func ensurePanel() -> GlassMenuPanel {
        if let panel { return panel }

        let rootView = PopoverView(
            session: model.session,
            preferences: model.preferences,
            updates: model.updates,
            windows: model.windows,
            menuList: model.menuList,
            onDismiss: { [weak self] in self?.closePanel() }
        )
        let host = IntrinsicHostingView(rootView: rootView)
        host.onIntrinsicSizeChange = { [weak self] size in
            self?.resizeVisiblePanel(to: size)
        }
        hostingView = host

        let initialSize = host.fittingSize
        host.frame = NSRect(origin: .zero, size: initialSize)
        host.autoresizingMask = [.width, .height]

        let panel = GlassMenuPanel(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.onEscape = { [weak self] in self?.closePanel() }

        if #available(macOS 26.0, *) {
            let glass = AdaptiveGlassView(frame: NSRect(origin: .zero, size: initialSize))
            glass.contentView = host
            panel.contentView = glass
        } else {
            let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: initialSize))
            effect.material = .popover
            effect.blendingMode = .behindWindow
            effect.state = .active
            effect.wantsLayer = true
            effect.layer?.cornerRadius = 18
            effect.layer?.masksToBounds = true
            effect.addSubview(host)
            panel.contentView = effect
        }

        self.panel = panel
        return panel
    }

    private func openPanel() {
        let panel = ensurePanel()
        guard let host = hostingView else { return }
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        positionPanel(panel, size: size)
        lastOpenDate = Date()
        model.setPopoverOpen(true)

        NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        NSApp.activate(ignoringOtherApps: true)
        if #available(macOS 14.0, *) {
            NSApp.activate()
        }
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { [weak self] in
            guard let self, let panel = self.panel, panel.isVisible else { return }
            self.installDismissMonitors()
        }
    }

    func closePanel() {
        removeDismissMonitors()
        guard let panel else { return }
        if panel.isVisible {
            lastCloseDate = Date()
            panel.orderOut(nil)
        }
        model.setPopoverOpen(false)
    }

    private func positionPanel(_ panel: NSPanel, size: CGSize) {
        let margin: CGFloat = 8
        let gap: CGFloat = 6
        if let button = statusItem?.button, let buttonWindow = button.window {
            let buttonRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
            let screen = buttonWindow.screen ?? NSScreen.main
            let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            var originX = buttonRect.midX - size.width / 2
            originX = min(max(originX, visible.minX + margin), visible.maxX - size.width - margin)
            let topY = min(buttonRect.minY - gap, visible.maxY - gap)
            anchoredOriginX = originX
            anchoredTopY = topY
            panel.setFrame(NSRect(x: originX, y: topY - size.height, width: size.width, height: size.height), display: true)
        } else {
            panel.setContentSize(size)
            panel.center()
            anchoredOriginX = panel.frame.minX
            anchoredTopY = panel.frame.maxY
        }
    }

    private func resizeVisiblePanel(to size: CGSize) {
        guard let panel, panel.isVisible else { return }
        let frame = NSRect(x: anchoredOriginX, y: anchoredTopY - size.height, width: size.width, height: size.height)
        panel.setFrame(frame, display: true)
    }

    private func installDismissMonitors() {
        removeDismissMonitors()
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isMouseInsideStatusButton() else { return }
                self.closePanel()
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, let panel = self.panel, panel.isVisible else { return event }
            if event.window == panel { return event }
            if self.isMouseInsideStatusButton() { return event }
            self.closePanel()
            return event
        }
    }

    private func isMouseInsideStatusButton() -> Bool {
        guard let button = statusItem?.button, let buttonWindow = button.window else { return false }
        let buttonRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        return buttonRect.contains(NSEvent.mouseLocation)
    }

    private func removeDismissMonitors() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }
    }

    func windowDidResize(_ notification: Notification) {
        guard let panel, panel.isVisible else { return }
        let targetOrigin = NSPoint(x: anchoredOriginX, y: anchoredTopY - panel.frame.height)
        if abs(panel.frame.minX - targetOrigin.x) > 0.5 || abs(panel.frame.minY - targetOrigin.y) > 0.5 {
            panel.setFrameOrigin(targetOrigin)
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        guard Date().timeIntervalSince(lastOpenDate) > 0.25, !isMouseInsideStatusButton() else { return }
        closePanel()
    }
}
