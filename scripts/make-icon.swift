// Draws Writer's app icon and writes Resources/AppIcon.icns plus site/icon.png.
// Run: swift scripts/make-icon.swift
import AppKit

func render(_ px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: s, y: s)

    // macOS icon grid: 824pt rounded square centred in 1024, with a soft shadow.
    let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = 28
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.set()
    NSColor(calibratedWhite: 0.1, alpha: 1).setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Deep graphite gradient.
    NSGradient(colors: [NSColor(calibratedRed: 0.17, green: 0.18, blue: 0.21, alpha: 1),
                        NSColor(calibratedRed: 0.07, green: 0.07, blue: 0.09, alpha: 1)])!
        .draw(in: shape, angle: -90)

    // Faint ruled lines, like paper.
    NSColor.white.withAlphaComponent(0.06).setFill()
    for i in 0..<5 {
        NSRect(x: 230, y: 300 + CGFloat(i) * 92, width: 564, height: 6).fill()
    }

    // A text caret: the one thing a writing app is about.
    let caret = NSBezierPath(roundedRect: NSRect(x: 478, y: 250, width: 68, height: 524), xRadius: 34, yRadius: 34)
    NSGradient(colors: [NSColor(calibratedRed: 0.55, green: 0.67, blue: 1.0, alpha: 1),
                        NSColor(calibratedRed: 0.36, green: 0.44, blue: 0.98, alpha: 1)])!
        .draw(in: caret, angle: -90)

    // Subtle top highlight on the tile edge.
    NSColor.white.withAlphaComponent(0.08).setStroke()
    let rim = NSBezierPath(roundedRect: tile.insetBy(dx: 2, dy: 2), xRadius: 183, yRadius: 183)
    rim.lineWidth = 3
    rim.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let fm = FileManager.default
let iconset = fm.temporaryDirectory.appendingPathComponent("Writer.iconset")
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try render(base * scale).representation(using: .png, properties: [:])!
            .write(to: iconset.appendingPathComponent(name))
    }
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
try p.run(); p.waitUntilExit()
let site = root.appendingPathComponent("site")
try? fm.createDirectory(at: site, withIntermediateDirectories: true)
try render(512).representation(using: .png, properties: [:])!.write(to: site.appendingPathComponent("icon.png"))
print("Wrote Resources/AppIcon.icns and site/icon.png")
