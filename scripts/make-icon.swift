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
    func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
    }

    // macOS icon grid: 824pt rounded square centred in 1024, with a soft drop shadow.
    let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
    NSGraphicsContext.saveGraphicsState()
    let drop = NSShadow()
    drop.shadowColor = NSColor.black.withAlphaComponent(0.32)
    drop.shadowBlurRadius = 26
    drop.shadowOffset = NSSize(width: 0, height: -12)
    drop.set()
    rgb(0x2B2A8C).setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Ink-blue to violet, with a soft glow from the top left.
    NSGraphicsContext.saveGraphicsState()
    shape.addClip()
    NSGradient(colors: [rgb(0x6B7CFF), rgb(0x4B3FD8), rgb(0x2A1F8F)], atLocations: [0, 0.55, 1], colorSpace: .sRGB)!
        .draw(in: shape, angle: -70)
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.28), NSColor.white.withAlphaComponent(0)])!
        .draw(fromCenter: NSPoint(x: 280, y: 860), radius: 0, toCenter: NSPoint(x: 280, y: 860), radius: 620, options: [])

    // The page: a white card, slightly turned, lifted off the tile.
    let page = NSRect(x: 262, y: 196, width: 500, height: 632)
    let turn = NSAffineTransform()
    turn.translateX(by: 512, yBy: 512)
    turn.rotate(byDegrees: -5)
    turn.translateX(by: -512, yBy: -512)
    turn.concat()
    let card = NSBezierPath(roundedRect: page, xRadius: 44, yRadius: 44)
    NSGraphicsContext.saveGraphicsState()
    let lift = NSShadow()
    lift.shadowColor = rgb(0x120A4A, 0.55)
    lift.shadowBlurRadius = 60
    lift.shadowOffset = NSSize(width: 0, height: -26)
    lift.set()
    rgb(0xFFFFFF).setFill()
    card.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [rgb(0xFFFFFF), rgb(0xEEF0F8)])!.draw(in: card, angle: -90)

    // Text on the page: a heading, body lines, a link, and the caret where you left off.
    func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor) {
        c.setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: h / 2, yRadius: h / 2).fill()
    }
    let left = page.minX + 70
    bar(left, 690, 250, 46, rgb(0x1C1D2B))                 // heading
    bar(left, 600, 360, 24, rgb(0xC9CCDC))
    bar(left, 548, 140, 24, rgb(0xC9CCDC))
    bar(left + 158, 548, 150, 24, rgb(0x5B5CF0))           // a [[link]]
    bar(left, 496, 330, 24, rgb(0xC9CCDC))
    bar(left, 412, 300, 24, rgb(0xC9CCDC))
    bar(left, 360, 200, 24, rgb(0xC9CCDC))
    // Caret
    NSGradient(colors: [rgb(0x7D8BFF), rgb(0x5B4BF0)])!
        .draw(in: NSBezierPath(roundedRect: NSRect(x: left + 218, y: 334, width: 20, height: 76), xRadius: 10, yRadius: 10), angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // Thin rim of light on the tile edge.
    NSColor.white.withAlphaComponent(0.16).setStroke()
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
