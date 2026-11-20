import AppKit

/// Collapsed sections. A folded heading hides everything up to the next heading of the same or a
/// higher level. Nothing in the text changes: the hidden characters (from the heading's own line
/// break to just before the section's last line break) are laid out at zero width, which also
/// joins them onto the heading's line, so no empty lines are left behind.
final class Folds {
    /// Code fences, so `# comments` inside them aren't taken for headings.
    var fences: () -> [NSRange] = { [] }
    /// Line starts of the folded headings, sorted.
    private(set) var headings: [Int] = []
    /// What each folded heading hides (same order as `headings`).
    private(set) var ranges: [NSRange] = []
    /// `ranges`, merged where nested folds overlap. What the layout manager hides.
    private(set) var hidden: [NSRange] = []
    /// The heading line under the mouse, which shows its fold chevron.
    var hover: Int?

    var isEmpty: Bool { headings.isEmpty }

    func isHidden(_ i: Int) -> Bool { hiddenRange(containing: i) != nil }

    /// The merged hidden range holding character `i`, if any.
    func hiddenRange(containing i: Int) -> NSRange? {
        var lo = 0, hi = hidden.count - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            let r = hidden[mid]
            if i < r.location { hi = mid - 1 } else if i >= NSMaxRange(r) { lo = mid + 1 } else { return r }
        }
        return nil
    }

    func isFolded(_ heading: Int) -> Bool { headings.contains(heading) }

    // MARK: Headings

    /// The level (1–6) of the heading line starting at `i`, outside code fences.
    func level(at i: Int, in ns: NSString) -> Int? {
        guard i < ns.length, i == 0 || ns.character(at: i - 1) == 10 else { return nil }
        guard !fences().contains(where: { NSLocationInRange(i, $0) }) else { return nil }
        let line = ns.lineRange(for: NSRange(location: i, length: 0))
        guard let m = MarkdownHighlighter.heading.firstMatch(in: ns as String, range: line), m.range.location == i else { return nil }
        return m.range(at: 2).length
    }

    /// What folding the heading at `h` would hide, or nil when its section is empty.
    func section(_ h: Int, in ns: NSString) -> NSRange? {
        guard let level = level(at: h, in: ns) else { return nil }
        let head = ns.lineRange(for: NSRange(location: h, length: 0))
        guard NSMaxRange(head) > h, ns.character(at: NSMaxRange(head) - 1) == 10 else { return nil }
        let start = NSMaxRange(head) - 1
        var end = ns.length
        let fences = self.fences()
        let rest = NSRange(location: NSMaxRange(head), length: ns.length - NSMaxRange(head))
        MarkdownHighlighter.heading.enumerateMatches(in: ns as String, range: rest) { m, _, stop in
            guard let m, !fences.contains(where: { NSLocationInRange(m.range.location, $0) }) else { return }
            if m.range(at: 2).length <= level { end = m.range.location; stop.pointee = true }
        }
        // Leave the section's last line break visible: it ends the heading's (now longer) paragraph.
        let stop = end > start + 1 && ns.character(at: end - 1) == 10 ? end - 1 : end
        let r = NSRange(location: start, length: stop - start)
        return r.length > 1 ? r : nil
    }

    /// The heading line start for character `i`, if that line is a heading.
    func headingLine(at i: Int, in ns: NSString) -> Int? {
        guard ns.length > 0 else { return nil }
        let line = ns.lineRange(for: NSRange(location: min(i, ns.length - 1), length: 0))
        return level(at: line.location, in: ns) != nil ? line.location : nil
    }

    /// The heading whose section holds `i` (the nearest heading line at or above it).
    func enclosingHeading(at i: Int, in ns: NSString) -> Int? {
        var p = min(i, max(0, ns.length - 1))
        while true {
            let line = ns.lineRange(for: NSRange(location: p, length: 0))
            if level(at: line.location, in: ns) != nil { return line.location }
            if line.location == 0 { return nil }
            p = line.location - 1
        }
    }

    // MARK: Changing

    /// Folds or unfolds; returns the characters whose layout changes.
    @discardableResult
    func set(_ h: Int, folded: Bool, in ns: NSString) -> NSRange? {
        if folded {
            guard !headings.contains(h), section(h, in: ns) != nil else { return nil }
            headings.append(h)
            headings.sort()
        } else {
            guard let i = headings.firstIndex(of: h) else { return nil }
            headings.remove(at: i)
        }
        return recompute(ns)
    }

    @discardableResult
    func setAll(_ hs: [Int], in ns: NSString) -> NSRange? {
        headings = hs.sorted()
        return recompute(ns)
    }

    /// Recomputes what's hidden; returns the union of the old and new hidden spans.
    @discardableResult
    func recompute(_ ns: NSString) -> NSRange? {
        let before = span(hidden)
        var hs: [Int] = [], rs: [NSRange] = []
        for h in headings { if let r = section(h, in: ns) { hs.append(h); rs.append(r) } }
        headings = hs
        ranges = rs
        var merged: [NSRange] = []
        for r in rs.sorted(by: { $0.location < $1.location }) {
            if let last = merged.last, r.location <= NSMaxRange(last) {
                merged[merged.count - 1] = NSUnionRange(last, r)
            } else {
                merged.append(r)
            }
        }
        hidden = merged
        switch (before, span(hidden)) {
        case let (a?, b?): return NSUnionRange(a, b)
        case let (a, b): return a ?? b
        }
    }

    private func span(_ rs: [NSRange]) -> NSRange? {
        guard let f = rs.first, let l = rs.last else { return nil }
        return NSUnionRange(f, l)
    }

    /// Keeps folds attached to their headings as the text changes. An edit that reaches into
    /// hidden text unfolds that section. `old` is the edited range before the change.
    func textChanged(old: NSRange, delta: Int, in ns: NSString) -> NSRange? {
        guard !headings.isEmpty else { return nil }
        let before = span(hidden)
        var kept: [Int] = []
        for (h, r) in zip(headings, ranges) {
            let inside = NSRange(location: r.location, length: r.length + 1)   // through the visible last break
            let touches = old.length > 0
                ? NSIntersectionRange(old, inside).length > 0
                : old.location > r.location && old.location <= NSMaxRange(r)
            if touches { continue }
            if NSMaxRange(old) <= h, old.location < h { kept.append(h + delta) }
            else if old.location == h, old.length == 0, delta > 0, h + delta <= ns.length, ns.character(at: h + delta - 1) == 10 {
                kept.append(h + delta)   // new lines typed above the heading push it down
            }
            else if old.location >= h { kept.append(h) }
        }
        headings = Array(Set(kept)).sorted()
        let after = recompute(ns)
        switch (before, after) {
        case let (a?, b?): return NSUnionRange(a, b)
        case let (a, b): return a ?? b
        }
    }

    func clear() {
        headings = []
        ranges = []
        hidden = []
        hover = nil
    }
}

// MARK: - Editor commands and mouse handling

extension EditorTextView {
    private var ns: NSString { string as NSString }

    /// Re-lays out `chars` (hidden glyphs are decided at glyph generation).
    func invalidateFolds(_ chars: NSRange?) {
        foldGutter.needsDisplay = true
        guard let chars, let lm = layoutManager, let ts = textStorage else { return }
        let r = NSIntersectionRange(NSRange(location: chars.location, length: chars.length + 1), NSRange(location: 0, length: ts.length))
        lm.invalidateGlyphs(forCharacterRange: r, changeInLength: 0, actualCharacterRange: nil)
        lm.invalidateLayout(forCharacterRange: r, actualCharacterRange: nil)
        needsDisplay = true
    }

    func toggleFold(at heading: Int) {
        invalidateFolds(folds.set(heading, folded: !folds.isFolded(heading), in: ns))
        // Keep the caret out of what just disappeared.
        let sel = selectedRange()
        if let r = folds.hiddenRange(containing: sel.location), sel.location > r.location {
            setSelectedRange(NSRange(location: r.location, length: 0))
        }
    }

    /// Edit ▸ Fold Section: folds the section the caret is in.
    @objc func foldSection(_ sender: Any?) {
        guard let h = folds.enclosingHeading(at: selectedRange().location, in: ns) else { NSSound.beep(); return }
        if folds.isFolded(h) { NSSound.beep(); return }
        guard folds.section(h, in: ns) != nil else { NSSound.beep(); return }
        toggleFold(at: h)
    }

    /// Edit ▸ Unfold Section: unfolds the heading on the caret's line (or the section it's in).
    @objc func unfoldSection(_ sender: Any?) {
        let i = selectedRange().location
        let h = [folds.headingLine(at: i, in: ns), folds.enclosingHeading(at: i, in: ns)]
            .compactMap { $0 }.first { folds.isFolded($0) }
        guard let h else { NSSound.beep(); return }
        toggleFold(at: h)
    }

    @objc func foldAll(_ sender: Any?) {
        var hs: [Int] = []
        let fences = folds.fences()
        MarkdownHighlighter.heading.enumerateMatches(in: string, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
            guard let m, !fences.contains(where: { NSLocationInRange(m.range.location, $0) }) else { return }
            hs.append(m.range.location)
        }
        invalidateFolds(folds.setAll(hs, in: ns))
        if let r = folds.hiddenRange(containing: selectedRange().location), selectedRange().location > r.location {
            setSelectedRange(NSRange(location: r.location, length: 0))
        }
    }

    @objc func unfoldAll(_ sender: Any?) { invalidateFolds(folds.setAll([], in: ns)) }

    /// Where the fold chevron for the heading at `h` is drawn (view coordinates).
    func chevronRect(for h: Int) -> NSRect? {
        guard let lm = layoutManager, h < ns.length else { return nil }
        let g = lm.glyphIndexForCharacter(at: h)
        let base = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil).minY + lm.location(forGlyphAt: g).y
        let f = (textStorage?.attribute(.font, at: h, effectiveRange: nil) as? NSFont) ?? .systemFont(ofSize: 15)
        let mid = base - f.capHeight / 2
        return NSRect(x: textContainerOrigin.x - 18, y: mid - 8 + textContainerOrigin.y, width: 16, height: 16)
    }

    /// The heading line at a point in the view, if any (for hover and clicks in the margin).
    func heading(atViewPoint p: NSPoint) -> Int? {
        guard let lm = layoutManager, let tc = textContainer, ns.length > 0 else { return nil }
        let q = NSPoint(x: max(0, p.x - textContainerOrigin.x), y: p.y - textContainerOrigin.y)
        var frac: CGFloat = 0
        let g = lm.glyphIndex(for: q, in: tc, fractionOfDistanceThroughGlyph: &frac)
        let rect = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil)
        guard q.y >= rect.minY, q.y <= rect.maxY else { return nil }
        return folds.headingLine(at: lm.characterIndexForGlyph(at: g), in: ns)
    }

    /// A click on the "…" after a folded heading unfolds it.
    func foldClick(_ event: NSEvent) -> Bool {
        guard !folds.isEmpty, let h = foldPill(at: convert(event.locationInWindow, from: nil)) else { return false }
        toggleFold(at: h)
        return true
    }

    /// Where the "…" marker after a folded heading is drawn.
    func pillRect(for h: Int) -> NSRect? {
        guard let lm = layoutManager, let tc = textContainer, let i = folds.ranges[safe: folds.headings.firstIndex(of: h)] else { return nil }
        let g = lm.glyphIndexForCharacter(at: i.location)
        let r = lm.boundingRect(forGlyphRange: NSRange(location: g, length: 1), in: tc)
        let base = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil).minY + lm.location(forGlyphAt: g).y
        let f = (textStorage?.attribute(.font, at: h, effectiveRange: nil) as? NSFont) ?? .systemFont(ofSize: 15)
        let height: CGFloat = 16
        return NSRect(x: r.minX + 8 + textContainerOrigin.x, y: base - f.xHeight / 2 - height / 2 + textContainerOrigin.y,
                      width: 26, height: height)
    }

    private func foldPill(at p: NSPoint) -> Int? {
        folds.headings.first { pillRect(for: $0)?.insetBy(dx: -3, dy: -3).contains(p) == true }
    }

    func updateFoldHover(_ event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let h = heading(atViewPoint: p)
        guard h != folds.hover else { return }
        folds.hover = h
        foldGutter.needsDisplay = true
    }

    /// Headings that show a chevron: every folded one, and the one under the mouse if it can fold.
    var chevronHeadings: [Int] {
        var shown = Set(folds.headings)
        // Cheap test for hover (a full section scan per redraw adds up in huge notes): anything below it.
        if let h = folds.hover, h < ns.length, NSMaxRange(ns.lineRange(for: NSRange(location: h, length: 0))) < ns.length { shown.insert(h) }
        return shown.filter { !folds.isHidden($0) }.sorted()
    }

    /// Draws a "…" pill after each folded heading. (Chevrons live in the gutter: NSTextView clips its
    /// own drawing to the text column.)
    func drawFoldMarks(in dirty: NSRect) {
        for h in folds.headings where !folds.isHidden(h) {
            guard let p = pillRect(for: h), p.intersects(dirty) else { continue }
            Palette.selection.setFill()
            NSBezierPath(roundedRect: p, xRadius: 5, yRadius: 5).fill()
            let dots = NSAttributedString(string: "•••", attributes: [
                .font: NSFont.systemFont(ofSize: 7, weight: .bold), .foregroundColor: NSColor.secondaryLabelColor, .kern: 1])
            let ds = dots.size()
            dots.draw(at: NSPoint(x: p.midX - ds.width / 2 + 0.5, y: p.midY - ds.height / 2))
        }
    }

    /// Keeps the caret out of hidden text: arrow keys and clicks step over a fold,
    /// anything else (search, a jump to a heading) opens it.
    func adjustSelectionForFolds(_ ranges: [NSValue], old: NSRange) -> [NSValue] {
        guard !folds.isEmpty, ranges.count == 1, let r = ranges.first?.rangeValue, r.length == 0,
              let hidden = folds.hiddenRange(containing: r.location), r.location > hidden.location else { return ranges }
        if isOwnEvent(NSApp.currentEvent) {
            let forward = r.location > old.location
            let to = forward ? min(NSMaxRange(hidden) + 1, ns.length) : hidden.location
            return [NSValue(range: NSRange(location: to, length: 0))]
        }
        // Opened from elsewhere: unfold every fold covering this spot.
        var changed: NSRange?
        while let h = zip(folds.headings, folds.ranges).first(where: { NSLocationInRange(r.location, $0.1) && r.location > $0.1.location })?.0 {
            let c = folds.set(h, folded: false, in: ns)
            changed = changed.map { a in c.map { NSUnionRange(a, $0) } ?? a } ?? c
        }
        invalidateFolds(changed)
        return ranges
    }
}

extension EditorTextView {
    /// True for a key press while the editor has focus, or a click inside it: the user moving the caret
    /// here, as opposed to a jump from search, the outline or a link.
    fileprivate func isOwnEvent(_ e: NSEvent?) -> Bool {
        guard let e, let window, e.window === window else { return false }
        switch e.type {
        case .keyDown: return window.firstResponder === self
        case .leftMouseDown, .leftMouseDragged, .leftMouseUp:
            return visibleRect.contains(convert(e.locationInWindow, from: nil))
        default: return false
        }
    }
}

/// The strip left of the text that holds fold chevrons. It only takes clicks on a chevron;
/// everywhere else, clicks go to the text view behind it.
final class FoldGutter: NSView {
    weak var editor: EditorTextView?
    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let editor, let sup = superview else { return nil }
        let p = sup.convert(point, to: editor)
        return editor.chevronHeadings.contains { editor.chevronRect(for: $0)?.insetBy(dx: -5, dy: -5).contains(p) == true } ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        guard let editor else { return }
        let p = editor.convert(event.locationInWindow, from: nil)
        if let h = editor.chevronHeadings.first(where: { editor.chevronRect(for: $0)?.insetBy(dx: -5, dy: -5).contains(p) == true }) {
            editor.toggleFold(at: h)
        }
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }

    override func draw(_ dirtyRect: NSRect) {
        guard let editor else { return }
        for h in editor.chevronHeadings {
            guard let r = editor.chevronRect(for: h).map({ convert($0, from: editor) }), r.intersects(dirtyRect) else { continue }
            let folded = editor.folds.isFolded(h)
            let c = NSBezierPath()
            let m = NSPoint(x: r.midX, y: r.midY), k: CGFloat = 3.5
            if folded {
                c.move(to: NSPoint(x: m.x - k / 2, y: m.y - k)); c.line(to: NSPoint(x: m.x + k / 2, y: m.y)); c.line(to: NSPoint(x: m.x - k / 2, y: m.y + k))
            } else {
                c.move(to: NSPoint(x: m.x - k, y: m.y - k / 2)); c.line(to: NSPoint(x: m.x, y: m.y + k / 2)); c.line(to: NSPoint(x: m.x + k, y: m.y - k / 2))
            }
            c.lineWidth = 1.6
            c.lineCapStyle = .round
            c.lineJoinStyle = .round
            (folded ? Palette.accent : NSColor.tertiaryLabelColor).setStroke()
            c.stroke()
        }
    }
}

private extension Array {
    subscript(safe i: Int?) -> Element? { guard let i, indices.contains(i) else { return nil }; return self[i] }
}
