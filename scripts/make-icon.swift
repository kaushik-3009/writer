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
    // Same palette as the site: paper white, ink, and the highlighter yellow of ==marked== text.
    let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
    NSGraphicsContext.saveGraphicsState()
    let drop = NSShadow()
    drop.shadowColor = NSColor.black.withAlphaComponent(0.28)
    drop.shadowBlurRadius = 24
    drop.shadowOffset = NSSize(width: 0, height: -10)
    drop.set()
    rgb(0xF6F7F9).setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.saveGraphicsState()
    shape.addClip()
    NSGradient(colors: [rgb(0xFFFFFF), rgb(0xF3F4F7), rgb(0xE6E8ED)], atLocations: [0, 0.6, 1], colorSpace: .sRGB)!
        .draw(in: shape, angle: -90)

    // The W, as a glyph outline so it can be centred on its ink rather than its line box.
    let font = NSFont.systemFont(ofSize: 540, weight: .black) as CTFont
    var ch: [UniChar] = Array("W".utf16), glyph = CGGlyph(0)
    CTFontGetGlyphsForCharacters(font, &ch, &glyph, 1)
    let outline = CTFontCreatePathForGlyph(font, glyph, nil)!
    let ink = outline.boundingBoxOfPath
    let ox = 512 - ink.midX, oy = 528 - ink.midY

    // Highlighter stroke across the lower half, slightly tilted like a real swipe.
    NSGraphicsContext.saveGraphicsState()
    let swipe = NSAffineTransform()
    swipe.translateX(by: 512, yBy: 400)
    swipe.rotate(byDegrees: 3)
    swipe.translateX(by: -512, yBy: -400)
    swipe.concat()
    rgb(0xFFD84A).setFill()
    NSBezierPath(roundedRect: NSRect(x: 226, y: 322, width: 572, height: 150), xRadius: 20, yRadius: 20).fill()
    NSGraphicsContext.restoreGraphicsState()

    ctx.saveGState()
    ctx.translateBy(x: ox, y: oy)
    ctx.addPath(outline)
    ctx.setFillColor(rgb(0x111318).cgColor)
    ctx.fillPath()
    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()

    // Hairline edge so the white tile holds its shape on a light Dock.
    rgb(0x111318, 0.10).setStroke()
    let rim = NSBezierPath(roundedRect: tile.insetBy(dx: 1, dy: 1), xRadius: 184, yRadius: 184)
    rim.lineWidth = 2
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
