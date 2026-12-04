import AppKit
import SwiftUI

enum FireflyTheme {
    static let amber = Color(red: 1, green: 196 / 255, blue: 61 / 255)
    static let gold = Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255)
    static let amberDeep = Color(red: 224 / 255, green: 132 / 255, blue: 0)
    static let amberText = adaptive(light: 0x944C00, dark: 0xFFD559)
    static let ink = Color(red: 0.15, green: 0.10, blue: 0.04)

    static let controlFill = Color.primary.opacity(0.08)
    static let controlHover = Color.primary.opacity(0.13)
    static let controlPressed = Color.primary.opacity(0.18)
    static let glassWell = adaptiveAlpha(light: (0, 0, 0, 0.06), dark: (1, 1, 1, 0.075))
    static let glassWellStroke = adaptiveAlpha(light: (0, 0, 0, 0.06), dark: (1, 1, 1, 0.09))
    static let glassWellSelected = adaptiveAlpha(light: (1, 0.72, 0.12, 0.22), dark: (0.98, 0.70, 0.14, 0.22))
    static let glassWellSelectedStroke = adaptiveAlpha(light: (0.78, 0.48, 0, 0.32), dark: (1, 0.78, 0.28, 0.46))
    static let glassInnerButton = adaptiveAlpha(light: (1, 1, 1, 0.72), dark: (1, 1, 1, 0.11))
    static let glassTextControl = Color.primary.opacity(0.90)
    static let glassTextMuted = Color.primary.opacity(0.74)
    static let segmentTrack = adaptiveAlpha(light: (0, 0, 0, 0.075), dark: (0, 0, 0, 0.26))
    static let segmentThumb = adaptiveAlpha(light: (1, 1, 1, 0.94), dark: (1, 1, 1, 0.18))
    static let groupFill = adaptiveAlpha(light: (1, 1, 1, 0.72), dark: (1, 1, 1, 0.055))
    static let groupStroke = Color.primary.opacity(0.085)

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    private static func adaptiveAlpha(
        light: (CGFloat, CGFloat, CGFloat, CGFloat),
        dark: (CGFloat, CGFloat, CGFloat, CGFloat)
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let c = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: c.3)
        })
    }
}

struct FireflyCard<Content: View>: View {
    @Environment(\.displayScale) private var scale
    var radius: CGFloat = 12
    var fill = FireflyTheme.groupFill
    var border = FireflyTheme.groupStroke
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(fill, in: shape)
            .overlay {
                shape.strokeBorder(border, lineWidth: max(0.5, 1 / scale))
                    .allowsHitTesting(false)
            }
    }
}

struct FireflyInteractiveStyle: ButtonStyle {
    var radius: CGFloat = 8
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        Surface(configuration: configuration, radius: radius, prominent: prominent)
    }

    private struct Surface: View {
        let configuration: Configuration
        let radius: CGFloat
        let prominent: Bool
        @State private var hovered = false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            configuration.label
                .foregroundStyle(prominent ? FireflyTheme.ink : Color.primary)
                .background {
                    if prominent {
                        shape.fill(LinearGradient(colors: [FireflyTheme.amber, FireflyTheme.gold],
                                                  startPoint: .top, endPoint: .bottom))
                    }
                }
                .overlay {
                    let overlayColor: Color = prominent
                        ? Color.black.opacity(configuration.isPressed ? 0.14 : (hovered ? 0.06 : 0))
                        : Color.primary.opacity(configuration.isPressed ? 0.13 : (hovered ? 0.065 : 0))
                    shape.fill(overlayColor).allowsHitTesting(false)
                }
                .contentShape(shape)
                .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? 0.98 : 1))
                .opacity(enabled ? 1 : 0.45)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
                .onHover { hovered = $0 }
        }
    }
}

struct FireflyPrimaryButton: View {
    let title: String
    var fullWidth = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .padding(.horizontal, 14)
                .frame(height: 28)
        }
        .buttonStyle(FireflyInteractiveStyle(radius: 14, prominent: true))
    }
}

struct FireflySegmentedControl<Item: Hashable>: View {
    let items: [Item]
    let title: (Item) -> String
    @Binding var selection: Item
    @Namespace private var indicator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.self) { item in
                let selected = selection == item
                Button { selection = item } label: {
                    Text(title(item))
                        .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? Color.primary : FireflyTheme.glassTextControl)
                        .frame(maxWidth: .infinity)
                        .frame(height: 24)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(FireflyTheme.segmentThumb)
                                    .shadow(color: .black.opacity(0.10), radius: 2, y: 0.5)
                                    .matchedGeometryEffect(id: "thumb", in: indicator)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2.5)
        .background(FireflyTheme.segmentTrack, in: Capsule())
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: selection)
    }
}

struct FireflyErrorBanner: View {
    let message: String
    var dismiss: (() -> Void)?

    var body: some View {
        FireflyCard(radius: 9, fill: .red.opacity(0.10), border: .red.opacity(0.24)) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                Text(message).font(.caption).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                if let dismiss {
                    Button(action: dismiss) { Image(systemName: "xmark").font(.caption2.weight(.semibold)).frame(width: 20, height: 20) }
                        .buttonStyle(FireflyInteractiveStyle(radius: 10)).accessibilityLabel("Dismiss error")
                }
            }.padding(8)
        }
    }
}

struct FireflyGlyphView: View {
    var color: Color
    var size: CGFloat

    var body: some View {
        Canvas { graphics, bounds in
            let scale = CGAffineTransform(scaleX: bounds.width / FireflyGlyph.size,
                                          y: bounds.height / FireflyGlyph.size)
            graphics.fill(Path(FireflyGlyph.wing).applying(scale), with: .foreground)
            graphics.fill(Path(FireflyGlyph.spark).applying(scale), with: .foreground)
        }
        .foregroundStyle(color)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

@MainActor
enum FireflyMenuIcon {
    static let resting = image(awake: false)
    static let awake = image(awake: true)

    private static func image(awake: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: FireflyGlyph.size, height: FireflyGlyph.size), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(FireflyGlyph.wing)
            context.addPath(FireflyGlyph.spark)
            if awake {
                context.setFillColor(CGColor(gray: 0, alpha: 1))
                context.fillPath()
            } else {
                context.setLineWidth(1.35)
                context.setLineJoin(.round)
                context.setLineCap(.round)
                context.setStrokeColor(CGColor(gray: 0, alpha: 1))
                context.strokePath()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = awake ? "Firefly awake" : "Firefly resting"
        return image
    }
}

/// Native Control Center style circular emblem: soft neutral when resting, warm luminous amber when active.
struct FireflyControlBadge: View {
    var awake: Bool
    var animate = false
    var size: CGFloat = 36
    @State private var pulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if awake {
                if animate && !reduceMotion {
                    Circle()
                        .fill(FireflyTheme.amber.opacity(pulsing ? 0.36 : 0.12))
                        .blur(radius: size * 0.22)
                        .scaleEffect(pulsing ? 1.14 : 1.0)
                        .animation(pulsing ? .easeInOut(duration: 2.2).repeatForever(autoreverses: true) : nil, value: pulsing)
                        .onAppear { pulsing = true }
                        .onDisappear { pulsing = false }
                }
                Circle()
                    .fill(LinearGradient(colors: [FireflyTheme.amber, FireflyTheme.amberDeep],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            } else {
                Circle().fill(FireflyTheme.glassWell)
            }
            FireflyGlyphView(color: awake ? .white : .primary, size: size * 0.56)
                .opacity(awake ? 1 : 0.72)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
