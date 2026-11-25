// Draws Writer's app icon and writes Resources/AppIcon.icns, site/icon.png and the site's favicons.
// Run: swift scripts/make-icon.swift
import AppKit

/// `tight` crops to the tile itself (no margin or shadow), for favicons; `opaque` fills the corners too.
/// Below 64 px the note is drawn in three chunky strokes so it still reads in a browser tab.
func render(_ px: Int, tight: Bool = false, opaque: Bool = false) -> NSBitmapImageRep {
    let small = px < 64
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / (tight ? 824 : 1024)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: s, y: s)
    if tight { ctx.translateBy(x: -100, y: -100) }
    if opaque { NSColor(srgbRed: 0.965, green: 0.969, blue: 0.976, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 1024, height: 1024).fill() }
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

    // A note in Markdown: a "#" heading, lines of text, one phrase marked with the
    // highlighter, and the caret where you're typing.
    func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor) {
        c.setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: h / 2, yRadius: h / 2).fill()
    }
    let inkC = rgb(0x111318), textC = rgb(0xC4C8D1)

    // "#", drawn from the system font's black weight and placed by its ink bounds.
    let font = NSFont.systemFont(ofSize: small ? 400 : 260, weight: .black) as CTFont
    var ch: [UniChar] = Array("#".utf16), glyph = CGGlyph(0)
    CTFontGetGlyphsForCharacters(font, &ch, &glyph, 1)
    let hash = CTFontCreatePathForGlyph(font, glyph, nil)!
    let hb = hash.boundingBoxOfPath
    let left: CGFloat = small ? 196 : 214, width: CGFloat = small ? 632 : 596, headTop: CGFloat = small ? 812 : 742
    ctx.saveGState()
    ctx.translateBy(x: left - hb.minX, y: headTop - hb.maxY)
    ctx.addPath(hash)
    ctx.setFillColor(inkC.cgColor)
    ctx.fillPath()
    ctx.restoreGState()
    let headMid = headTop - hb.height / 2
    let headX = left + hb.width + (small ? 60 : 44)
    bar(headX, headMid - (small ? 60 : 32), left + width - headX, small ? 120 : 64, inkC)   // heading text

    if small {
        // One highlighted line under the heading.
        rgb(0xFFD84A).setFill()
        NSBezierPath(roundedRect: NSRect(x: left - 16, y: 232, width: width + 32, height: 210), xRadius: 40, yRadius: 40).fill()
        bar(left + 44, 287, width - 88, 100, inkC)
    } else {

    // Three body lines, evenly spaced; the middle one has a ==highlighted== phrase.
    let l1: CGFloat = 498, l2: CGFloat = 406, l3: CGFloat = 314, h: CGFloat = 40
    bar(left, l1 - h / 2, width, h, textC)
    bar(left, l2 - h / 2, 196, h, textC)
    NSGraphicsContext.saveGraphicsState()
    let tilt = NSAffineTransform()
    tilt.translateX(by: left + 410, yBy: l2)
    tilt.rotate(byDegrees: 2)
    tilt.translateX(by: -(left + 410), yBy: -l2)
    tilt.concat()
    rgb(0xFFD84A).setFill()
    NSBezierPath(roundedRect: NSRect(x: left + 222, y: l2 - 40, width: width - 222 + 8, height: 80), xRadius: 14, yRadius: 14).fill()
    NSGraphicsContext.restoreGraphicsState()
    bar(left + 248, l2 - h / 2, width - 248 - 22, h, inkC)
    bar(left, l3 - h / 2, 380, h, textC)
    // The caret, where you're typing.
    inkC.setFill()
    NSBezierPath(roundedRect: NSRect(x: left + 406, y: l3 - 34, width: 18, height: 68), xRadius: 9, yRadius: 9).fill()
    }

    NSGraphicsContext.restoreGraphicsState()

    // Hairline edge so the white tile holds its shape on a light Dock.
    rgb(0x111318, 0.10).setStroke()
    let rim = NSBezierPath(roundedRect: tile.insetBy(dx: 1, dy: 1), xRadius: 184, yRadius: 184)
    rim.lineWidth = small ? 28 : 2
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
// Favicons: cropped to the tile so it fills a browser tab, an .ico with 16/32/48 px, and an opaque
// square for iOS home screens (which round the corners themselves).
try render(64, tight: true).representation(using: .png, properties: [:])!.write(to: site.appendingPathComponent("favicon.png"))
try render(180, tight: true, opaque: true).representation(using: .png, properties: [:])!.write(to: site.appendingPathComponent("apple-touch-icon.png"))
let ico = CGImageDestinationCreateWithURL(site.appendingPathComponent("favicon.ico") as CFURL, "com.microsoft.ico" as CFString, 3, nil)!
for px in [16, 32, 48] { CGImageDestinationAddImage(ico, render(px, tight: true).cgImage!, nil) }
guard CGImageDestinationFinalize(ico) else { fatalError("Couldn't write favicon.ico") }
print("Wrote Resources/AppIcon.icns, site/icon.png and favicons")
