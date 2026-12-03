import AppKit
import FireflyCore
import SwiftUI

enum SessionTab: String, CaseIterable {
    case quick = "Quick", custom = "Custom", until = "Until", app = "App"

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
        let font = NSFont.monospacedDigitSystemFont(ofSize: 18, weight: .bold)
        field.font = font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 18) } ?? font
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
        VStack(spacing: 9) {
            HStack(spacing: 8) {
                stepper("Hours", value: Binding(get: { minutes / 60 }, set: { hours in
                    minutes = min(1440, hours * 60 + minutes % 60)
                }), maximum: 24)
                stepper("Minutes", value: Binding(get: { minutes % 60 }, set: { remainder in
                    minutes = minutes / 60 * 60 + remainder
                }), maximum: minutes < 1440 ? 59 : 0)
            }
            HStack(spacing: 6) {
                ForEach([45, 90, 180, 360], id: \.self) { value in
                    timeChip(value == 90 ? "90m" : durationText(value), selected: minutes == value) {
                        minutes = value
                    }
                }
            }
            Spacer(minLength: 0)
            FireflyPrimaryButton(title: "Start for \(durationText(minutes))", fullWidth: true) {
                start(.duration(Double(minutes * 60)))
            }.disabled(minutes == 0)
        }
    }

    private func stepper(_ title: String, value: Binding<Int>, maximum: Int) -> some View {
        FireflyCard(radius: 10) {
            HStack(spacing: 2) {
                stepButton("minus", label: "Decrease \(title.lowercased())") { value.wrappedValue -= 1 }.disabled(value.wrappedValue == 0)
                VStack(spacing: 1) {
                    BoundedDigitField(value: value, maximum: maximum, zeroPadWidth: 0, label: title)
                        .frame(height: 22)
                    Text(title).font(.caption2).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity)
                stepButton("plus", label: "Increase \(title.lowercased())") { value.wrappedValue += 1 }.disabled(value.wrappedValue >= maximum)
            }.padding(6)
        }
    }
}

@MainActor
private func stepButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Image(systemName: symbol).font(.caption.weight(.semibold)).frame(width: 24, height: 24)
            .background(FireflyTheme.card, in: Capsule())
    }.buttonStyle(FireflyButtonStyle(radius: 12)).accessibilityLabel(label)
}

@MainActor
private func timeChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Text(title).font(.caption.weight(.medium))
            .frame(maxWidth: .infinity).frame(height: 22)
            .background(selected ? FireflyTheme.amber.opacity(0.18) : FireflyTheme.card, in: Capsule())
    }.buttonStyle(FireflyButtonStyle(radius: 11))
        .accessibilityAddTraits(selected ? .isSelected : [])
}

struct UntilSessionPanel: View {
    @Binding var time: Date
    let start: (SessionMode) -> Void

    private var hour: Int { Calendar.current.component(.hour, from: time) }
    private var minute: Int { Calendar.current.component(.minute, from: time) }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                card(.hour, title: "Hour", maximum: 23) { increasing in
                    setTime(hour: (hour + (increasing ? 1 : 23)) % 24, minute: minute)
                }
                Text(":").font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary).accessibilityHidden(true)
                card(.minute, title: "Min", maximum: 59) { increasing in
                    let next = increasing ? (minute / 5 + 1) * 5 : ((minute + 59) / 5) * 5
                    setTime(hour: hour, minute: next % 60)
                }
            }
            HStack(spacing: 6) {
                ForEach([12, 18, 22, 0], id: \.self) { preset in
                    timeChip(String(format: "%02d:00", preset), selected: hour == preset && minute == 0) {
                        setTime(hour: preset, minute: 0)
                    }
                }
            }
            TimelineView(.everyMinute) { timeline in
                if let target = deadline(from: timeline.date) {
                    let day = Calendar.current.isDate(target, inSameDayAs: timeline.date) ? "Today" : "Tomorrow"
                    let remaining = Int(ceil(target.timeIntervalSince(timeline.date) / 60))
                    Label("\(day) · \(durationText(remaining)) from now", systemImage: "clock")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }.frame(height: 14)
            FireflyPrimaryButton(title: String(format: "Keep Awake Until %02d:%02d", hour, minute), fullWidth: true) {
                if let target = deadline(from: Date()) { start(.until(target)) }
            }
        }
    }

    private func card(_ field: Calendar.Component, title: String, maximum: Int,
                      step: @escaping (Bool) -> Void) -> some View {
        let label = field == .hour ? "hour" : "minute"
        let value = Binding<Int>(
            get: { Calendar.current.component(field, from: time) },
            set: { setTime(hour: field == .hour ? $0 : hour, minute: field == .minute ? $0 : minute) }
        )
        return FireflyCard(radius: 10) {
            HStack(spacing: 2) {
                stepButton("minus", label: "Decrease \(label)") { step(false) }
                VStack(spacing: 1) {
                    BoundedDigitField(value: value, maximum: maximum, zeroPadWidth: 2, label: label.capitalized)
                        .frame(height: 22)
                    Text(title).font(.caption2).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity)
                stepButton("plus", label: "Increase \(label)") { step(true) }
            }.padding(.horizontal, 6).frame(height: 48)
        }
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
        FireflyCard(radius: 10) {
            Group {
                if apps.isEmpty {
                    VStack(spacing: 7) {
                        Image(systemName: "macwindow").font(.title2)
                        Text("No running apps").font(.callout.weight(.medium))
                        Text("Open an app to link a session.").font(.caption)
                    }.foregroundStyle(.secondary).frame(maxWidth: .infinity)
                } else {
                    ScrollView { rows }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            .frame(height: 132)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(apps, id: \.processIdentifier) { app in
                Button { select(app) } label: {
                    HStack(spacing: 8) {
                        if let icon = app.icon {
                            Image(nsImage: icon).resizable().interpolation(.high).frame(width: 20, height: 20)
                        } else { Image(systemName: "macwindow").frame(width: 20) }
                        Text(app.localizedName ?? "Application").font(.callout).lineLimit(1)
                        Spacer()
                        if case .whileAppRunning(_, _, let pid) = mode, pid == app.processIdentifier {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(FireflyTheme.amberText)
                                .accessibilityLabel("Session active")
                        }
                    }.padding(.horizontal, 10).frame(height: 33)
                }.buttonStyle(FireflyButtonStyle(radius: 6))
            }
        }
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
            Picker("Session Type", selection: $tab) {
                ForEach(SessionPickerTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().pickerStyle(.segmented)

            Group {
                switch tab {
                case .custom: CustomSessionPanel(minutes: $minutes, start: start)
                case .until: UntilSessionPanel(time: $time, start: start)
                }
            }.frame(height: 132)
        }
        .padding(14).frame(width: 336)
        .tint(FireflyTheme.amberText)
    }
}
