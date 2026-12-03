import CoreGraphics

// Shared by the application and the ICNS generator. The 18 pt canvas is y-down;
// the extra space above the wing balances its weight against the smaller spark.
enum FireflyGlyph {
    static let size: CGFloat = 18

    static var wing: CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 2.12, y: 2.65))
        p.addLine(to: CGPoint(x: 5.54, y: 2.65))
        p.addQuadCurve(to: CGPoint(x: 7.63, y: 3.42), control: CGPoint(x: 6.71, y: 2.65))
        p.addLine(to: CGPoint(x: 10.13, y: 5.51))
        p.addQuadCurve(to: CGPoint(x: 11.80, y: 5.47), control: CGPoint(x: 10.98, y: 6.22))
        p.addLine(to: CGPoint(x: 14.96, y: 2.58))
        p.addCurve(to: CGPoint(x: 16.95, y: 3.47), control1: CGPoint(x: 15.88, y: 1.74),
                   control2: CGPoint(x: 16.95, y: 2.24))
        p.addLine(to: CGPoint(x: 16.95, y: 6.24))
        p.addQuadCurve(to: CGPoint(x: 15.67, y: 9.14), control: CGPoint(x: 16.95, y: 7.97))
        p.addLine(to: CGPoint(x: 12.36, y: 12.17))
        p.addQuadCurve(to: CGPoint(x: 10.36, y: 12.22), control: CGPoint(x: 11.39, y: 13.06))
        p.addLine(to: CGPoint(x: 1.46, y: 4.82))
        p.addCurve(to: CGPoint(x: 2.12, y: 2.65), control1: CGPoint(x: 0.46, y: 3.99),
                   control2: CGPoint(x: 0.81, y: 2.65))
        p.closeSubpath()
        return p
    }

    static var spark: CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 4.25, y: 10.88))
        p.addQuadCurve(to: CGPoint(x: 5.80, y: 10.80), control: CGPoint(x: 4.96, y: 10.10))
        p.addLine(to: CGPoint(x: 8.00, y: 12.63))
        p.addQuadCurve(to: CGPoint(x: 8.08, y: 14.12), control: CGPoint(x: 9.00, y: 13.40))
        p.addLine(to: CGPoint(x: 4.68, y: 16.77))
        p.addCurve(to: CGPoint(x: 2.56, y: 15.86), control1: CGPoint(x: 3.69, y: 17.54),
                   control2: CGPoint(x: 2.56, y: 17.22))
        p.addLine(to: CGPoint(x: 2.56, y: 13.79))
        p.addQuadCurve(to: CGPoint(x: 3.36, y: 11.86), control: CGPoint(x: 2.56, y: 12.74))
        p.closeSubpath()
        return p
    }
}
