import AppKit

extension NSAttributedString.Key {
    /// Markdown syntax hidden in live preview: laid out with zero width.
    static let writerHidden = NSAttributedString.Key("WriterHidden")
    /// On the "[ ]" of a task; value is true when checked. Drawn as a checkbox.
    static let writerCheckbox = NSAttributedString.Key("WriterCheckbox")
    /// On a "-", "*" or "+" list marker. Drawn as a bullet.
    static let writerBullet = NSAttributedString.Key("WriterBullet")
    /// On a "---" line. Drawn as a horizontal rule.
    static let writerRule = NSAttributedString.Key("WriterRule")
    /// On a block quote line. Gets a bar in the margin.
    static let writerQuote = NSAttributedString.Key("WriterQuote")
    /// On a fenced code block. Gets one rounded background for the whole block.
    static let writerCodeBlock = NSAttributedString.Key("WriterCodeBlock")
    /// On the text of an inline `code` span. Gets a rounded background.
    static let writerCodeSpan = NSAttributedString.Key("WriterCodeSpan")
    /// On ==highlighted== text. Gets a rounded marker background.
    static let writerMark = NSAttributedString.Key("WriterMark")

    static let writerKeys: [NSAttributedString.Key] = [.writerHidden, .writerCheckbox, .writerBullet, .writerRule,
                                                       .writerQuote, .writerCodeBlock, .writerCodeSpan, .writerMark, .writerLink,
                                                       .writerImage, .writerFigure, .writerInlineFigure]
}

/// TextKit 1 layout manager for live preview: hides syntax characters as zero-width glyphs,
/// and draws the bits plain text can't show (checkboxes, bullets, rules, quote bars, code backgrounds).
/// The text itself is never changed, so the file on disk stays plain Markdown.
final class MarkdownLayoutManager: NSLayoutManager, NSLayoutManagerDelegate {
    override init() {
        super.init()
        delegate = self
    }
    /// Collapsed sections: their characters are laid out at zero width, line breaks included.
    weak var folds: Folds?
    /// Where rendered figures were last drawn (view coordinates), so a click on one can edit its source.
    var figureRects: [(rect: NSRect, chars: NSRange)] = []

    required init?(coder: NSCoder) { fatalError() }

    // MARK: Hiding

    func layoutManager(_ lm: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
                       properties props: UnsafePointer<NSLayoutManager.GlyphProperty>,
                       characterIndexes charIndexes: UnsafePointer<Int>, font aFont: NSFont,
                       forGlyphRange glyphRange: NSRange) -> Int {
        guard let ts = lm.textStorage else { return 0 }
        let n = glyphRange.length
        var changed: [NSLayoutManager.GlyphProperty]?
        var run = NSRange(0, 0)
        var hidden = false
        let folds = self.folds.flatMap { $0.isEmpty ? nil : $0 }
        for i in 0..<n {
            let ci = charIndexes[i]
            guard ci < ts.length else { continue }
            if !NSLocationInRange(ci, run) {
                hidden = ts.attribute(.writerHidden, at: ci, effectiveRange: &run) != nil
            }
            if hidden || folds?.isHidden(ci) == true {
                if changed == nil { changed = Array(UnsafeBufferPointer(start: props, count: n)) }
                changed![i] = .controlCharacter
            }
        }
        guard let changed else { return 0 }   // 0 = keep the default glyphs
        changed.withUnsafeBufferPointer {
            lm.setGlyphs(glyphs, properties: $0.baseAddress!, characterIndexes: charIndexes, font: aFont, forGlyphRange: glyphRange)
        }
        return n
    }

    /// Hidden characters become zero-width control glyphs rather than null glyphs: TextKit ignores a
    /// paragraph's spacing-before when its first glyphs are null, which would squash headings together.
    func layoutManager(_ lm: NSLayoutManager, shouldUse action: NSLayoutManager.ControlCharacterAction,
                       forControlCharacterAt charIndex: Int) -> NSLayoutManager.ControlCharacterAction {
        if let folds, !folds.isEmpty, folds.isHidden(charIndex) { return .zeroAdvancement }   // line breaks too
        guard let ts = lm.textStorage, charIndex < ts.length,
              ts.attribute(.writerHidden, at: charIndex, effectiveRange: nil) != nil,
              !action.contains(.paragraphBreak), !action.contains(.lineBreak) else { return action }   // keep line breaks
        return .zeroAdvancement
    }

    // MARK: Geometry helpers

    private func glyphs(_ chars: NSRange) -> NSRange { glyphRange(forCharacterRange: chars, actualCharacterRange: nil) }

    /// Baseline y of the line holding glyph `g`, in view coordinates.
    private func baseline(_ g: Int, _ origin: NSPoint) -> CGFloat {
        lineFragmentRect(forGlyphAt: g, effectiveRange: nil).minY + location(forGlyphAt: g).y + origin.y
    }

    private func font(at i: Int) -> NSFont {
        (textStorage?.attribute(.font, at: i, effectiveRange: nil) as? NSFont) ?? .systemFont(ofSize: 15)
    }

    private func each(_ key: NSAttributedString.Key, in chars: NSRange, _ body: (Any, NSRange) -> Void) {
        let folds = self.folds.flatMap { $0.isEmpty ? nil : $0 }
        textStorage?.enumerateAttribute(key, in: chars) { v, r, _ in
            guard let v else { return }
            if let folds, folds.isHidden(r.location) { return }   // nothing inside a folded section is drawn
            body(v, r)
        }
    }

    // MARK: Drawing

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        guard let ts = textStorage, let tc = textContainers.first else { return }
        let chars = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        let pad = tc.lineFragmentPadding

        // One rounded background per code block, spanning the text column.
        var drawnBlocks = Set<Int>()
        each(.writerCodeBlock, in: chars) { _, r in
            var block = NSRange(0, 0)
            _ = ts.attribute(.writerCodeBlock, at: r.location, longestEffectiveRange: &block, in: NSRange(0, ts.length))
            guard drawnBlocks.insert(block.location).inserted else { return }
            let g = glyphs(block)
            guard g.length > 0 else { return }
            let first = lineFragmentRect(forGlyphAt: g.location, effectiveRange: nil)
            let last = lineFragmentRect(forGlyphAt: NSMaxRange(g) - 1, effectiveRange: nil)
            let rect = NSRect(x: first.minX + pad, y: first.minY, width: tc.size.width - 2 * pad,
                              height: last.maxY - first.minY).offsetBy(dx: origin.x, dy: origin.y)
            Theme.codeBackground.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
        }

        // Inline code and highlights: a rounded chip behind the text, sized to the font rather than the line.
        chips(.writerCodeSpan, in: chars, tc, origin, color: Theme.codeBackground)
        chips(.writerMark, in: chars, tc, origin, color: Theme.markBackground)

        // Block quotes: a bar in the margin, continuous across the quote's lines.
        each(.writerQuote, in: chars) { _, r in
            enumerateLineFragments(forGlyphRange: glyphs(r)) { rect, _, _, _, _ in
                let bar = NSRect(x: rect.minX + pad + origin.x, y: rect.minY + origin.y, width: 3, height: rect.height)
                Theme.quoteBar.setFill()
                NSBezierPath(roundedRect: bar, xRadius: 1.5, yRadius: 1.5).fill()
            }
        }
    }

    private func chips(_ key: NSAttributedString.Key, in chars: NSRange, _ tc: NSTextContainer, _ origin: NSPoint, color: NSColor) {
        each(key, in: chars) { _, r in
            // Skip hidden syntax at either end so the chip hugs the visible text.
            var vis = r
            while vis.length > 0, textStorage?.attribute(.writerHidden, at: vis.location, effectiveRange: nil) != nil {
                vis.location += 1; vis.length -= 1
            }
            while vis.length > 0, textStorage?.attribute(.writerHidden, at: NSMaxRange(vis) - 1, effectiveRange: nil) != nil {
                vis.length -= 1
            }
            let g = glyphs(vis)
            guard g.length > 0 else { return }
            let f = font(at: vis.location)
            enumerateEnclosingRects(forGlyphRange: g, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                    in: tc) { rect, _ in
                let base = self.baseline(self.glyphIndex(for: NSPoint(x: rect.minX + 1, y: rect.midY), in: tc), origin)
                let chip = NSRect(x: rect.minX + origin.x - 3, y: base - f.ascender - 1.5,
                                  width: rect.width + 6, height: f.ascender - f.descender + 3)
                color.setFill()
                NSBezierPath(roundedRect: chip, xRadius: 4, yRadius: 4).fill()
            }
        }
    }

    // Underlines and strike-throughs of folded text would still draw as specks at the fold.
    override func drawUnderline(forGlyphRange glyphRange: NSRange, underlineType: NSUnderlineStyle, baselineOffset: CGFloat,
                                lineFragmentRect: NSRect, lineFragmentGlyphRange: NSRange, containerOrigin: NSPoint) {
        if let folds, !folds.isEmpty, folds.isHidden(characterIndexForGlyph(at: glyphRange.location)) { return }
        super.drawUnderline(forGlyphRange: glyphRange, underlineType: underlineType, baselineOffset: baselineOffset,
                            lineFragmentRect: lineFragmentRect, lineFragmentGlyphRange: lineFragmentGlyphRange, containerOrigin: containerOrigin)
    }
    override func drawStrikethrough(forGlyphRange glyphRange: NSRange, strikethroughType: NSUnderlineStyle, baselineOffset: CGFloat,
                                    lineFragmentRect: NSRect, lineFragmentGlyphRange: NSRange, containerOrigin: NSPoint) {
        if let folds, !folds.isEmpty, folds.isHidden(characterIndexForGlyph(at: glyphRange.location)) { return }
        super.drawStrikethrough(forGlyphRange: glyphRange, strikethroughType: strikethroughType, baselineOffset: baselineOffset,
                                lineFragmentRect: lineFragmentRect, lineFragmentGlyphRange: lineFragmentGlyphRange, containerOrigin: containerOrigin)
    }

    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
        guard let tc = textContainers.first else { return }
        let chars = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)

        each(.writerCheckbox, in: chars) { v, r in
            let g = glyphs(r)
            guard g.length > 0 else { return }
            let f = font(at: r.location)
            let box = boundingRect(forGlyphRange: g, in: tc)
            let side = (f.capHeight * 1.4).rounded()
            let rect = NSRect(x: box.minX + origin.x + 1, y: baseline(g.location, origin) - f.capHeight / 2 - side / 2,
                              width: side, height: side)
            Self.drawCheckbox(in: rect, checked: (v as? Bool) == true)
        }

        each(.writerBullet, in: chars) { _, r in
            let g = glyphs(r)
            guard g.length > 0 else { return }
            let f = font(at: r.location)
            let box = boundingRect(forGlyphRange: g, in: tc)
            let d = max(5, (f.pointSize * 0.36).rounded())
            let cy = baseline(g.location, origin) - f.xHeight / 2
            let dot = NSRect(x: box.midX + origin.x - d / 2, y: cy - d / 2, width: d, height: d)
            NSColor.secondaryLabelColor.setFill()
            NSBezierPath(ovalIn: dot).fill()
        }

        // Inline images, stacked below the paragraph that links them (space reserved by the highlighter).
        if let ts = textStorage {
            let ns = ts.mutableString
            var drawn = Set<Int>()
            each(.writerImage, in: chars) { _, r in
                let para = ns.paragraphRange(for: NSRange(location: r.location, length: 0))
                guard drawn.insert(para.location).inserted else { return }
                let last = max(para.location, NSMaxRange(para) - 1)
                let g = glyphIndexForCharacter(at: last)
                let frag = lineFragmentRect(forGlyphAt: g, effectiveRange: nil)
                let used = lineFragmentUsedRect(forGlyphAt: g, effectiveRange: nil)
                var y = used.maxY + 6 + origin.y
                ts.enumerateAttribute(.writerImage, in: para) { v, _, _ in
                    guard let url = v as? URL, let size = ImageCache.displaySize(url) else { return }
                    let rect = NSRect(x: frag.minX + tc.lineFragmentPadding + origin.x, y: y, width: size.width, height: size.height)
                    if let img = ImageCache.thumbnail(url, size: size) {
                        NSGraphicsContext.saveGraphicsState()
                        NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).addClip()
                        img.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                        NSGraphicsContext.restoreGraphicsState()
                    }
                    y += size.height + 14
                }
            }
        }

        figureRects.removeAll { NSIntersectionRange($0.chars, chars).length > 0 || $0.chars.location >= (textStorage?.length ?? 0) }
        each(.writerFigure, in: chars) { v, r in
            guard let key = v as? String, let fig = FigureRenderer.shared.cached(key) else { return }
            let g = glyphIndexForCharacter(at: r.location)
            let frag = lineFragmentRect(forGlyphAt: g, effectiveRange: nil)
            let used = lineFragmentUsedRect(forGlyphAt: g, effectiveRange: nil)
            let room = tc.size.width - 2 * tc.lineFragmentPadding
            let rect = NSRect(x: frag.minX + tc.lineFragmentPadding + origin.x + max(0, (room - fig.size.width) / 2).rounded(),
                              y: used.maxY + 8 + origin.y,
                              width: fig.size.width, height: fig.size.height)
            fig.image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            figureRects.append((rect, NSRange(r.location, 0)))
        }
        each(.writerInlineFigure, in: chars) { v, r in
            guard let key = v as? String, let fig = FigureRenderer.shared.cached(key) else { return }
            let g = glyphIndexForCharacter(at: r.location)
            let frag = lineFragmentRect(forGlyphAt: g, effectiveRange: nil)
            let loc = location(forGlyphAt: g)
            let baseline = frag.minY + loc.y + origin.y
            let rect = NSRect(x: frag.minX + loc.x + origin.x, y: baseline + fig.descent - fig.size.height,
                              width: fig.size.width, height: fig.size.height)
            fig.image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            figureRects.append((rect, NSRange(r.location, 0)))
        }

        each(.writerRule, in: chars) { _, r in
            let g = glyphs(r)
            guard g.length > 0 else { return }
            let frag = lineFragmentRect(forGlyphAt: g.location, effectiveRange: nil)
            let used = lineFragmentUsedRect(forGlyphAt: g.location, effectiveRange: nil)
            let line = NSRect(x: frag.minX + tc.lineFragmentPadding + origin.x, y: (used.midY + origin.y).rounded(),
                              width: tc.size.width - 2 * tc.lineFragmentPadding, height: 1)
            NSColor.separatorColor.setFill()
            line.fill()
        }
    }

    static func drawCheckbox(in rect: NSRect, checked: Bool) {
        let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.75, dy: 0.75), xRadius: 4, yRadius: 4)
        if checked {
            Palette.accent.setFill()
            path.fill()
            let tick = NSBezierPath()
            tick.move(to: NSPoint(x: rect.minX + rect.width * 0.26, y: rect.minY + rect.height * 0.52))
            tick.line(to: NSPoint(x: rect.minX + rect.width * 0.43, y: rect.minY + rect.height * 0.69))
            tick.line(to: NSPoint(x: rect.minX + rect.width * 0.75, y: rect.minY + rect.height * 0.33))
            tick.lineWidth = 1.8
            tick.lineCapStyle = .round
            tick.lineJoinStyle = .round
            NSColor.white.setStroke()
            tick.stroke()
        } else {
            path.lineWidth = 1.5
            NSColor.secondaryLabelColor.setStroke()
            path.stroke()
        }
    }
}
