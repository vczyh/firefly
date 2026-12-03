import AppKit
import SwiftUI

enum FireflyTheme {
    static let amber = Color(red: 1, green: 184 / 255, blue: 48 / 255)
    static let honey = Color(red: 1, green: 209 / 255, blue: 102 / 255)
    static let gold = Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255)
    static let ink = Color(red: 0.15, green: 0.10, blue: 0.045)
    static let midnight = Color(red: 0.075, green: 0.11, blue: 0.17)
    static let moon = Color(red: 0.72, green: 0.81, blue: 0.92)
    static let amberText = adaptive(light: 0x845006, dark: 0xFFD166)
    static let moonText = adaptive(light: 0x4F6378, dark: 0xBECEE1)
    static let card = Color.primary.opacity(0.045)
    static let edge = Color.primary.opacity(0.14)

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }
}

struct FireflyCard<Content: View>: View {
    @Environment(\.displayScale) private var scale
    var radius: CGFloat = 12
    var fill = FireflyTheme.card
    var border = FireflyTheme.edge
    @ViewBuilder var content: Content

    var body: some View {
        content
            .background(fill, in: shape)
            .overlay { shape.strokeBorder(border, lineWidth: 1 / scale).allowsHitTesting(false) }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
}

struct FireflyButtonStyle: ButtonStyle {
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
                        shape.fill(LinearGradient(colors: [FireflyTheme.honey, FireflyTheme.amber],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
                }
                .overlay {
                    shape.fill(Color.primary.opacity(configuration.isPressed ? 0.12 : (hovered ? 0.065 : 0)))
                        .allowsHitTesting(false)
                }
                .contentShape(shape)
                .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? 0.97 : (hovered ? 1.012 : 1)))
                .opacity(enabled ? 1 : 0.48)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovered)
                .onHover { hovered = $0 }
        }
    }
}

private struct FireflyActionLabel: View {
    let title: String
    var fullWidth = false

    var body: some View {
        Text(title).font(.system(size: 12, weight: .medium)).fixedSize()
            .padding(.horizontal, 12).frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 30)
    }
}

struct FireflyPrimaryButton: View {
    let title: String
    var fullWidth = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            FireflyActionLabel(title: title, fullWidth: fullWidth)
        }
        .buttonStyle(FireflyButtonStyle(prominent: true))
    }
}

struct FireflySecondaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            FireflyCard(radius: 8, fill: Color.primary.opacity(0.06)) {
                FireflyActionLabel(title: title)
            }
        }.buttonStyle(FireflyButtonStyle())
    }
}

struct FireflyErrorBanner: View {
    let message: String
    var dismiss: (() -> Void)?

    var body: some View {
        FireflyCard(radius: 9, fill: .red.opacity(0.09), border: .red.opacity(0.24)) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                Text(message).font(.caption).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                if let dismiss {
                    Button(action: dismiss) { Image(systemName: "xmark").frame(width: 22, height: 22) }
                        .buttonStyle(FireflyButtonStyle()).accessibilityLabel("Dismiss error")
                }
            }.padding(9)
        }
    }
}

private extension FireflyGlyph {
    static func fill(in context: CGContext, wingColor: CGColor, sparkColor: CGColor, glow: Bool) {
        context.setFillColor(wingColor)
        context.addPath(wing)
        context.fillPath()
        context.saveGState()
        if glow {
            context.setShadow(offset: .zero, blur: 0.8, color: sparkColor.copy(alpha: 0.38))
        }
        context.setFillColor(sparkColor)
        context.addPath(spark)
        context.fillPath()
        context.restoreGState()
    }

    static let brightWing = CGColor(srgbRed: 1, green: 224 / 255, blue: 102 / 255, alpha: 1)
    static let brightSpark = CGColor(srgbRed: 1, green: 176 / 255, blue: 32 / 255, alpha: 1)
    static let silverWing = CGColor(srgbRed: 0.91, green: 0.94, blue: 0.98, alpha: 1)
    static let silverSpark = CGColor(srgbRed: 0.78, green: 0.84, blue: 0.91, alpha: 1)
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

struct FireflyEmblemView: View {
    var awake: Bool
    var animate = false
    var size: CGFloat = 44
    @State private var pulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let light = awake ? FireflyTheme.amber : FireflyTheme.moon
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(red: 0.23, green: 0.27, blue: 0.33), FireflyTheme.midnight],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            let glow = Circle().fill(RadialGradient(colors: [light, .clear], center: UnitPoint(x: 0.39, y: 0.65),
                                                    startRadius: 0, endRadius: size * 0.55))
            if awake && animate && !reduceMotion {
                glow.opacity(pulsing ? 0.37 : 0.22)
                    .animation(pulsing ? .easeInOut(duration: 2.2).repeatForever(autoreverses: true) : nil, value: pulsing)
                    .onAppear { pulsing = true }
                    .onDisappear { pulsing = false }
            } else {
                glow.opacity(0.22)
            }
            Canvas { graphics, bounds in
                graphics.withCGContext { context in
                    context.scaleBy(x: bounds.width / FireflyGlyph.size, y: bounds.height / FireflyGlyph.size)
                    FireflyGlyph.fill(in: context,
                                      wingColor: awake ? FireflyGlyph.brightWing : FireflyGlyph.silverWing,
                                      sparkColor: awake ? FireflyGlyph.brightSpark : FireflyGlyph.silverSpark,
                                      glow: awake)
                }
            }.frame(width: size * 0.70, height: size * 0.70)
            Circle().strokeBorder(light.opacity(0.36), lineWidth: 0.7)
        }
        .frame(width: size, height: size)
        .shadow(color: light.opacity(awake ? 0.24 : 0.08), radius: size * 0.16)
        .accessibilityHidden(true)
    }
}

// Layered silhouettes stay low on the horizon so the status text retains its contrast.
struct FireflyHorizon: View {
    let awake: Bool

    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let color = awake ? FireflyTheme.amberText : FireflyTheme.moonText
            for ridge in 0..<2 {
                let offset = CGFloat(ridge) * h * 0.12
                var path = Path()
                path.move(to: CGPoint(x: 0, y: h))
                path.addQuadCurve(to: CGPoint(x: w * 0.62, y: h * 0.80 + offset),
                                  control: CGPoint(x: w * 0.3, y: h * 0.61 + offset))
                path.addQuadCurve(to: CGPoint(x: w, y: h * 0.49 + offset),
                                  control: CGPoint(x: w * 0.78, y: h * 0.85 + offset))
                path.addLine(to: CGPoint(x: w, y: h))
                path.closeSubpath()
                context.fill(path, with: .color(color.opacity(0.055)))
            }
            for (x, y, r) in [(0.71, 0.23, 0.85), (0.78, 0.37, 1.2), (0.94, 0.15, 0.8), (0.66, 0.68, 0.8)] {
                context.fill(Path(ellipseIn: CGRect(x: w*x, y: h*y, width: 2*r, height: 2*r)),
                             with: .color(color.opacity(0.34)))
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
