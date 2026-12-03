import AppKit
import SwiftUI

@main
private enum IconGenerator {
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    static func color(_ rgb: UInt32, alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: alpha)
    }

    static func gradient(_ start: CGColor, _ end: CGColor) -> CGGradient {
        CGGradient(colorsSpace: space, colors: [start, end] as CFArray, locations: [0, 1])!
    }

    static func render(size: Int) throws -> Data {
        guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                                      bytesPerRow: size * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw NSError(domain: "Icon", code: 1)
        }
        // Use the same top-left coordinate system as the status item and SwiftUI Canvas.
        context.translateBy(x: 0, y: CGFloat(size))
        context.scaleBy(x: CGFloat(size) / 1024, y: -CGFloat(size) / 1024)
        let tile = CGRect(x: 46, y: 46, width: 932, height: 932)
        let background = RoundedRectangle(cornerRadius: 210, style: .continuous).path(in: tile).cgPath
        let top = CGPoint(x: tile.midX, y: tile.minY)
        let bottom = CGPoint(x: tile.midX, y: tile.maxY)
        context.addPath(background)
        context.clip()
        context.drawLinearGradient(gradient(color(0x161B26), color(0x0B0E14)),
                                   start: top, end: bottom, options: [])

        let scale = tile.width * 0.58 / FireflyGlyph.wing.boundingBoxOfPath.width
        let origin = CGPoint(x: tile.midX - FireflyGlyph.size * scale / 2,
                             y: tile.midY - FireflyGlyph.size * scale / 2)
        let spark = FireflyGlyph.spark.boundingBoxOfPath
        let halo = CGPoint(x: origin.x + spark.midX * scale, y: origin.y + spark.midY * scale)
        context.drawRadialGradient(gradient(color(0xFFB020, alpha: 0.105), color(0xFFB020, alpha: 0)),
                                   startCenter: halo, startRadius: 0, endCenter: halo, endRadius: 260, options: [])

        context.saveGState()
        context.addPath(background)
        context.setLineWidth(5)
        context.replacePathWithStrokedPath()
        context.clip()
        context.drawLinearGradient(gradient(color(0xDCE6FF, alpha: 0.23), color(0xDCE6FF, alpha: 0.04)),
                                   start: top, end: bottom, options: [])
        context.restoreGState()

        context.translateBy(x: origin.x, y: origin.y)
        context.scaleBy(x: scale, y: scale)
        context.addPath(FireflyGlyph.wing)
        context.addPath(FireflyGlyph.spark)
        context.clip()
        context.drawLinearGradient(gradient(color(0xFFE36E), color(0xF59E0B)),
                                   start: CGPoint(x: 10, y: 3), end: CGPoint(x: 6, y: 16),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

        guard let image = context.makeImage(),
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw NSError(domain: "Icon", code: 2)
        }
        return data
    }

    static func main() throws {
        guard CommandLine.arguments.count == 2 else {
            FileHandle.standardError.write(Data("Usage: generate_icon output.icns\n".utf8))
            exit(1)
        }
        let output = URL(fileURLWithPath: CommandLine.arguments[1])
        let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("Firefly-\(UUID().uuidString).iconset")
        try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: iconset) }
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let suffix = scale == 2 ? "@2x" : ""
                try render(size: size * scale).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
            }
        }
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
        process.arguments = ["-c", "icns", iconset.path, "-o", output.path]
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 { throw NSError(domain: "iconutil", code: Int(process.terminationStatus)) }
    }
}
