import AppKit
import Foundation

func color(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
    NSColor(
        calibratedRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func drawIcon(size: Int, logo: NSImage, to url: URL) throws {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw NSError(domain: "icon", code: 1)
    }
    rep.size = NSSize(width: size, height: size)
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else {
        throw NSError(domain: "icon", code: 2)
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    context.cgContext.setShouldAntialias(true)
    context.cgContext.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)

    NSColor.clear.setFill()
    NSRect(x: 0, y: 0, width: 1024, height: 1024).fill()

    let tileRect = NSRect(x: 56, y: 56, width: 912, height: 912)
    let tile = NSBezierPath(roundedRect: tileRect, xRadius: 210, yRadius: 210)

    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.20)
    shadow.shadowBlurRadius = 30
    shadow.shadowOffset = NSSize(width: 0, height: -14)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()

    let background = NSGradient(colorsAndLocations:
        (color(0xFDFBF7), 0.0),
        (color(0xF8F5EF), 0.55),
        (color(0xF1ECE3), 1.0)
    )
    background?.draw(in: tile, angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.saveGraphicsState()
    tile.addClip()
    let glow = NSGradient(colorsAndLocations:
        (color(0xFF9F1C, alpha: 0.10), 0.0),
        (color(0xFF9F1C, alpha: 0.0), 1.0)
    )
    glow?.draw(
        fromCenter: NSPoint(x: 512, y: 420),
        radius: 20,
        toCenter: NSPoint(x: 512, y: 420),
        radius: 520,
        options: []
    )

    let logoRect = NSRect(x: 92, y: 92, width: 840, height: 840)
    NSGraphicsContext.current?.imageInterpolation = .high
    logo.draw(in: logoRect)
    NSGraphicsContext.restoreGraphicsState()

    let border = NSBezierPath(
        roundedRect: tileRect.insetBy(dx: 2, dy: 2),
        xRadius: 208,
        yRadius: 208
    )
    border.lineWidth = 3
    NSColor.white.withAlphaComponent(0.45).setStroke()
    border.stroke()

    NSGraphicsContext.restoreGraphicsState()

    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "icon", code: 3)
    }
    try data.write(to: url)
}

let iconsetPath = CommandLine.arguments.dropFirst().first ?? "AppIcon.iconset"
let logoPath = CommandLine.arguments.dropFirst(2).first
    ?? "Resources/mandalina-logo.png"
let output = URL(fileURLWithPath: iconsetPath)
guard let logo = NSImage(contentsOfFile: logoPath) else {
    fputs("Logo bulunamadı: \(logoPath)\n", stderr)
    exit(1)
}
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

let files: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png"),
]

for (size, name) in files {
    try drawIcon(size: size, logo: logo, to: output.appendingPathComponent(name))
}
print("Icons written to \(output.path)")
