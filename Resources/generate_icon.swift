import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count > 1 else {
    fputs("Usage: generate_icon.swift <output_iconset_dir>\n", stderr)
    exit(1)
}

let iconsetDir = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

func cgColor(_ hex: UInt32, alpha: CGFloat = 1.0) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return CGColor(red: r, green: g, blue: b, alpha: alpha)
}

func renderIcon(px: Int) -> Data? {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    cg.setShouldAntialias(true)
    cg.interpolationQuality = .high

    let s = CGFloat(px)
    let cs = CGColorSpaceCreateDeviceRGB()

    // Flat macOS squircle in single cohesive brand blue
    let inset = s * 0.08
    let bgRect = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let cornerRadius = s * 0.20
    let bgPath = CGPath(roundedRect: bgRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    cg.saveGState()
    cg.addPath(bgPath)
    cg.clip()
    let subtleGrad = CGGradient(
        colorsSpace: cs,
        colors: [cgColor(0x0A74DA), cgColor(0x005BB5)] as CFArray,
        locations: [0.0, 1.0]
    )!
    cg.drawLinearGradient(subtleGrad, start: CGPoint(x: 0, y: s), end: CGPoint(x: 0, y: 0), options: [])
    cg.restoreGState()

    // Crisp inner hairline
    cg.saveGState()
    cg.addPath(bgPath)
    cg.setStrokeColor(cgColor(0x000000, alpha: 0.10))
    cg.setLineWidth(max(1.0, s * 0.012))
    cg.strokePath()
    cg.restoreGState()

    // Back geometric chevron (translucent white)
    let back = CGMutablePath()
    back.move(to: CGPoint(x: s * 0.25, y: s * 0.72))
    back.addLine(to: CGPoint(x: s * 0.44, y: s * 0.72))
    back.addLine(to: CGPoint(x: s * 0.62, y: s * 0.50))
    back.addLine(to: CGPoint(x: s * 0.44, y: s * 0.28))
    back.addLine(to: CGPoint(x: s * 0.25, y: s * 0.28))
    back.addLine(to: CGPoint(x: s * 0.43, y: s * 0.50))
    back.closeSubpath()
    cg.setFillColor(cgColor(0xFFFFFF, alpha: 0.48))
    cg.addPath(back)
    cg.fillPath()

    // Forward geometric flow chevron (solid white)
    let front = CGMutablePath()
    front.move(to: CGPoint(x: s * 0.42, y: s * 0.72))
    front.addLine(to: CGPoint(x: s * 0.60, y: s * 0.72))
    front.addLine(to: CGPoint(x: s * 0.78, y: s * 0.50))
    front.addLine(to: CGPoint(x: s * 0.60, y: s * 0.28))
    front.addLine(to: CGPoint(x: s * 0.42, y: s * 0.28))
    front.addLine(to: CGPoint(x: s * 0.60, y: s * 0.50))
    front.closeSubpath()
    cg.setFillColor(cgColor(0xFFFFFF, alpha: 1.0))
    cg.addPath(front)
    cg.fillPath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for (px, filename) in sizes {
    if let png = renderIcon(px: px) {
        try png.write(to: iconsetDir.appendingPathComponent(filename))
    }
}
