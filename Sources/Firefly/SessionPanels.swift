import AppKit
import FireflyCore
import SwiftUI

enum SessionTab: String, CaseIterable {
    case quick = "Quick", custom = "Custom", until = "Until", app = "App"

    static let panelHeight: CGFloat = 112

    var icon: String {
        switch self {
        case .quick: "bolt"
        case .custom: "slider.horizontal.3"
        case .until: "clock"
        case .app: "macwindow"
        }
    }
}

func durationText(_ minutes: Int) -> String {
    let hours = minutes / 60
    let remainder = minutes % 60
    if hours == 0 { return "\(remainder)m" }
    return remainder == 0 ? "\(hours)h" : "\(hours)h \(remainder)m"
}

private final class DigitFieldEditor: NSTextView {
    var validator: BoundedIntegerFormatter?

    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        if let replacementString,
           validator?.permitsReplacement(in: string, range: affectedCharRange, with: replacementString) != true {
            return false
        }
        return super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
    }

    override func setMarkedText(_ text: Any, selectedRange: NSRange, replacementRange: NSRange) {
        // Input methods can display a composition before AppKit asks about a committed edit.
        let range = replacementRange.location == NSNotFound
            ? (hasMarkedText() ? markedRange() : self.selectedRange()) : replacementRange
        guard let draft = (text as? NSAttributedString)?.string ?? (text as? String),
              validator?.permitsReplacement(in: string, range: range, with: draft) == true else { return }
        super.setMarkedText(text, selectedRange: selectedRange, replacementRange: replacementRange)
    }
}

private final class DigitFieldCell: NSTextFieldCell {
    let editor = DigitFieldEditor()

    override func fieldEditor(for controlView: NSView) -> NSTextView? { editor }
}

private final class DigitTextField: NSTextField {
    private var hasClickedInEditor = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var needsPanelToBecomeKey: Bool { true }

    override func mouseDown(with event: NSEvent) {
        if let window {
            if #available(macOS 14.0, *) { NSApp.activate() }
            else { NSApp.activate(ignoringOtherApps: true) }
            window.makeKeyAndOrderFront(nil)
        }
        // AppKit can install the editor before mouseDown, then collapse its initial selection.
        if !hasClickedInEditor && event.clickCount == 1 {
            selectText(nil)
            hasClickedInEditor = currentEditor() != nil
        } else {
            super.mouseDown(with: event)
        }
    }

    override func textDidEndEditing(_ notification: Notification) {
        hasClickedInEditor = false
        super.textDidEndEditing(notification)
    }
}

private struct BoundedDigitField: NSViewRepresentable {
    @Binding var value: Int
    let maximum: Int
    let zeroPadWidth: Int
    let label: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = DigitTextField()
        let cell = DigitFieldCell(textCell: "")
        cell.allowedInputSourceLocales = [NSAllRomanInputSourcesLocaleIdentifier]
        cell.editor.isFieldEditor = true
        cell.editor.validator = context.coordinator.formatter
        field.cell = cell
        field.isEditable = true
        field.isSelectable = true
        field.isEnabled = true
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.alignment = .center
        let font = NSFont.monospacedDigitSystemFont(ofSize: 17, weight: .semibold)
        field.font = font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 17) } ?? font
        field.maximumNumberOfLines = 1
        field.usesSingleLineMode = true
        field.delegate = context.coordinator
        field.setAccessibilityLabel(label)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.binding = $value
        coordinator.formatter.maximum = maximum

        if let editor = field.currentEditor() {
            // A stepper or preset can change the value while the field still has focus.
            if coordinator.lastValue != value {
                editor.string = coordinator.formatter.string(for: value) ?? ""
                editor.selectAll(nil)
            }
        } else if let display = coordinator.formatter.string(for: value), field.stringValue != display {
            field.stringValue = display
        }
        coordinator.lastValue = value
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var binding: Binding<Int>
        let formatter: BoundedIntegerFormatter
        var lastValue: Int

        init(_ parent: BoundedDigitField) {
            binding = parent.$value
            formatter = BoundedIntegerFormatter(maximum: parent.maximum, zeroPadWidth: parent.zeroPadWidth)
            lastValue = parent.value
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField, let text = field.currentEditor()?.string,
                  let number = formatter.integer(from: text) else { return }
            lastValue = number
            binding.wrappedValue = number
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            field.stringValue = formatter.string(for: binding.wrappedValue) ?? ""
        }
    }
}

struct CustomSessionPanel: View {
    @Binding var minutes: Int
    let start: (SessionMode) -> Void

    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 7) {
                stepper("Hours", value: Binding(get: { minutes / 60 }, set: { hours in
                    minutes = min(1440, hours * 60 + minutes % 60)
                }), maximum: 24)
                stepper("Minutes", value: Binding(get: { minutes % 60 }, set: { remainder in
                    minutes = minutes / 60 * 60 + remainder
                }), maximum: minutes < 1440 ? 59 : 0)
            }
            HStack(spacing: 5) {
                ForEach([45, 90, 180, 360], id: \.self) { value in
                    TimeChip(title: value == 90 ? "90m" : durationText(value), selected: minutes == value) {
                        minutes = value
                    }
                }
            }
            Spacer(minLength: 0)
            FireflyPrimaryButton(title: "Start for \(durationText(minutes))", fullWidth: true) {
                start(.duration(Double(minutes * 60)))
            }.disabled(minutes == 0)
        }.frame(height: SessionTab.panelHeight, alignment: .top)
    }

    private func stepper(_ title: String, value: Binding<Int>, maximum: Int) -> some View {
        SessionStepper(title: title, value: value, maximum: maximum, zeroPadWidth: 0,
                       canDecrease: value.wrappedValue > 0, canIncrease: value.wrappedValue < maximum) { increasing in
            value.wrappedValue += increasing ? 1 : -1
        }
    }
}

private struct SessionStepper: View {
    let title: String
    @Binding var value: Int
    let maximum: Int
    let zeroPadWidth: Int
    var accessibilityTitle: String? = nil
    var canDecrease = true
    var canIncrease = true
    let step: (Bool) -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return HStack(spacing: 2) {
            stepButton(increasing: false).disabled(!canDecrease)
            VStack(spacing: 0) {
                BoundedDigitField(value: $value, maximum: maximum, zeroPadWidth: zeroPadWidth, label: accessibilityTitle ?? title)
                    .frame(height: 21)
                Text(title).font(.system(size: 9.5, weight: .medium)).foregroundStyle(FireflyTheme.glassTextMuted)
            }.frame(maxWidth: .infinity)
            stepButton(increasing: true).disabled(!canIncrease)
        }
        .padding(.horizontal, 6)
        .frame(height: 42)
        .background(FireflyTheme.glassWell, in: shape)
        .overlay { shape.strokeBorder(FireflyTheme.glassWellStroke, lineWidth: 0.5).allowsHitTesting(false) }
    }

    private func stepButton(increasing: Bool) -> some View {
        Button { step(increasing) } label: {
            Image(systemName: increasing ? "plus" : "minus")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(FireflyTheme.glassTextControl)
                .frame(width: 22, height: 22)
                .background(FireflyTheme.glassInnerButton, in: Circle())
        }
        .buttonStyle(FireflyInteractiveStyle(radius: 11))
        .accessibilityLabel("\(increasing ? "Increase" : "Decrease") \((accessibilityTitle ?? title).lowercased())")
    }
}

private struct TimeChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? FireflyTheme.amberText : FireflyTheme.glassTextControl)
                .frame(maxWidth: .infinity)
                .frame(height: 22)
                .background(selected ? FireflyTheme.glassWellSelected : FireflyTheme.glassWell, in: Capsule())
        }
        .buttonStyle(FireflyInteractiveStyle(radius: 11))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct UntilSessionPanel: View {
    @Binding var time: Date
    let start: (SessionMode) -> Void

    private var hour: Int { Calendar.current.component(.hour, from: time) }
    private var minute: Int { Calendar.current.component(.minute, from: time) }

    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 4) {
                card(.hour, title: "Hour", maximum: 23) { increasing in
                    setTime(hour: (hour + (increasing ? 1 : 23)) % 24, minute: minute)
                }
                Text(":").font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(FireflyTheme.glassTextMuted).accessibilityHidden(true)
                card(.minute, title: "Min", maximum: 59) { increasing in
                    let next = increasing ? (minute / 5 + 1) * 5 : ((minute + 59) / 5) * 5
                    setTime(hour: hour, minute: next % 60)
                }
            }
            HStack(spacing: 5) {
                ForEach([12, 18, 22, 0], id: \.self) { preset in
                    TimeChip(title: String(format: "%02d:00", preset), selected: hour == preset && minute == 0) {
                        setTime(hour: preset, minute: 0)
                    }
                }
            }
            Spacer(minLength: 0)
            FireflyPrimaryButton(title: String(format: "Keep Awake Until %02d:%02d", hour, minute), fullWidth: true) {
                if let target = deadline(from: Date()) { start(.until(target)) }
            }
        }.frame(height: SessionTab.panelHeight, alignment: .top)
    }

    private func card(_ field: Calendar.Component, title: String, maximum: Int,
                      step: @escaping (Bool) -> Void) -> some View {
        let label = field == .hour ? "hour" : "minute"
        let value = Binding<Int>(
            get: { Calendar.current.component(field, from: time) },
            set: { setTime(hour: field == .hour ? $0 : hour, minute: field == .minute ? $0 : minute) }
        )
        return SessionStepper(title: title, value: value, maximum: maximum, zeroPadWidth: 2,
                              accessibilityTitle: label.capitalized, step: step)
    }

    private func setTime(hour: Int, minute: Int) {
        if let selection = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0,
                                                  of: Date(), matchingPolicy: .nextTime) {
            time = selection
        }
    }

    private func deadline(from now: Date) -> Date? {
        SessionManager.nextOccurrence(hour: hour, minute: minute, now: now)
    }
}

struct AppSessionPanel: View {
    let mode: SessionMode?
    let select: (NSRunningApplication) -> Void
    let apps: [NSRunningApplication]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        Group {
            if apps.isEmpty {
                VStack(spacing: 5) {
                    Image(systemName: "macwindow").font(.title3)
                    Text("No running apps").font(.system(size: 12, weight: .medium))
                    Text("Open an app to link a session.").font(.system(size: 11))
                }.foregroundStyle(.secondary).frame(maxWidth: .infinity)
            } else {
                ScrollView { rows }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .frame(height: SessionTab.panelHeight)
        .background(FireflyTheme.glassWell, in: shape)
        .overlay { shape.strokeBorder(FireflyTheme.glassWellStroke, lineWidth: 0.5).allowsHitTesting(false) }
        .clipShape(shape)
    }

    private var rows: some View {
        VStack(spacing: 1) {
            ForEach(apps, id: \.processIdentifier) { app in
                let isSelected: Bool = {
                    if case .whileAppRunning(_, _, let pid) = mode { return pid == app.processIdentifier }
                    return false
                }()
                Button { select(app) } label: {
                    HStack(spacing: 8) {
                        if let icon = app.icon {
                            Image(nsImage: icon).resizable().interpolation(.high).frame(width: 18, height: 18)
                        } else {
                            Image(systemName: "macwindow").frame(width: 18)
                        }
                        Text(app.localizedName ?? "Application")
                            .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                            .lineLimit(1)
                        Spacer()
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(FireflyTheme.amberText)
                                .accessibilityLabel("Session active")
                        }
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 30)
                }.buttonStyle(FireflyInteractiveStyle(radius: 7))
            }
        }.padding(3)
    }
}

enum SessionPickerTab: String, CaseIterable {
    case custom = "Custom", until = "Until"
}

struct SessionPickerView: View {
    @State var tab: SessionPickerTab
    let start: (SessionMode) -> Void
    @State private var minutes = 45
    @State private var time = Date.now.addingTimeInterval(3600)

    var body: some View {
        VStack(spacing: 12) {
            FireflySegmentedControl(items: SessionPickerTab.allCases, title: \.rawValue, selection: $tab)

            Group {
                switch tab {
                case .custom: CustomSessionPanel(minutes: $minutes, start: start)
                case .until: UntilSessionPanel(time: $time, start: start)
                }
            }.frame(height: SessionTab.panelHeight)
        }
        .padding(14).frame(width: 304)
        .tint(FireflyTheme.gold)
    }
}
