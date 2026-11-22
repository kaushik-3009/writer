import AppKit

/// Plain-text NSTextView (TextKit 1) with Markdown niceties:
/// ⌘-click links, [[ autocomplete, list continuation, and formatting toggles.
final class EditorTextView: NSTextView {
    var noteNames: () -> [String] = { [] }
    var onFollowLink: (String) -> Void = { _ in }
    var maxContentWidth: CGFloat = 700 { didSet { updateInsets() } }
    /// Collapsed sections (see Folding.swift).
    let folds = Folds()
    lazy var foldGutter: FoldGutter = {
        let g = FoldGutter()
        g.editor = self
        addSubview(g)
        return g
    }()
    /// Vim keys (Vim.swift), when turned on in Settings.
    let vim = Vim()
    var vimOn = false {
        didSet {
            guard vimOn != oldValue else { return }
            vim.mode = vimOn ? .normal : .insert
            if vimOn { setSelectedRange(NSRange(location: Vim.clamp(string as NSString, selectedRange().location), length: 0)) }
            syncVimCaret()
        }
    }
    var lastVimBlock: NSRect?

    override func keyDown(with event: NSEvent) {
        if vimOn, !hasMarkedText(), vimKey(event) { return }
        super.keyDown(with: event)
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if vimOn { syncVimCaret() }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if vimOn, let r = lastVimBlock { setNeedsDisplay(r.insetBy(dx: -2, dy: -2)) }
        return ok
    }

    private var foldObserver: NSObjectProtocol?
    private var pendingEdit: NSRange?

    override func shouldChangeText(in range: NSRange, replacementString: String?) -> Bool {
        let ok = super.shouldChangeText(in: range, replacementString: replacementString)
        if ok, !folds.isEmpty { pendingEdit = range }
        return ok
    }

    /// Keeps folds attached to their headings as the text is edited.
    func startFolding(fences: @escaping () -> [NSRange]) {
        folds.fences = fences
        (layoutManager as? MarkdownLayoutManager)?.folds = folds
        guard let ts = textStorage else { return }
        foldObserver = NotificationCenter.default.addObserver(forName: NSTextStorage.didProcessEditingNotification, object: ts, queue: nil) { [weak self] n in
            guard let self, let ts = n.object as? NSTextStorage, ts.editedMask.contains(.editedCharacters), !self.folds.isEmpty else { return }
            // The text view knows exactly what was replaced; the storage's edited range also covers restyling.
            let delta = ts.changeInLength
            let old = self.pendingEdit ?? NSRange(location: ts.editedRange.location, length: max(0, ts.editedRange.length - delta))
            self.pendingEdit = nil
            let changed = self.folds.textChanged(old: old, delta: delta, in: ts.string as NSString)
            // The layout manager hears about this edit next; re-lay out what else changed afterwards.
            DispatchQueue.main.async { [weak self] in self?.invalidateFolds(changed) }
        }
    }

    private static let listRx = try! NSRegularExpression(pattern: #"^([ \t]*)([-*+]|(\d{1,9})([.)]))([ \t]+)(\[[ xX]\][ \t]+)?"#)
    private static let taskRx = try! NSRegularExpression(pattern: #"^([ \t]*(?:[-*+]|\d{1,9}[.)])[ \t]+)\[([ xX])\]"#)
    private static let bulletRx = try! NSRegularExpression(pattern: #"^([ \t]*(?:[-*+]|\d{1,9}[.)])[ \t]+)"#)

    /// Dim everything except the paragraph being written.
    var focusMode = false { didSet { needsDisplay = true } }
    /// Keep the line being written vertically centred.
    var typewriter = false { didSet { updateInsets(); centerCaret() } }

    // MARK: Layout — keep a readable line length, centered.

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateInsets()
    }

    private func updateInsets() {
        let side = max(28, ((frame.width - maxContentWidth) / 2).rounded())
        // Typewriter mode needs room to centre the first and last lines.
        let visible = enclosingScrollView?.contentSize.height ?? 0
        let vertical = typewriter ? max(40, (visible / 2).rounded()) : 40
        let inset = NSSize(width: side, height: vertical)
        if textContainerInset != inset { textContainerInset = inset }
        foldGutter.frame = NSRect(x: max(0, side - 26), y: 0, width: 26, height: bounds.height)
    }

    // MARK: Focus & typewriter

    /// The current paragraph's rectangle in view coordinates.
    private func focusRect() -> NSRect? {
        guard let lm = layoutManager, let tc = textContainer, let ts = textStorage else { return nil }
        let ns = ts.mutableString
        let sel = selectedRange()
        guard sel.location <= ns.length else { return nil }
        var para = ns.paragraphRange(for: NSRange(sel.location, 0))
        if ns.length == 0 || (para.length == 0 && sel.location == ns.length) {
            return lm.extraLineFragmentRect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
        }
        if para.length > 1, ns.character(at: NSMaxRange(para) - 1) == 10 { para.length -= 1 }
        let g = lm.glyphRange(forCharacterRange: para, actualCharacterRange: nil)
        var rect = lm.boundingRect(forGlyphRange: g, in: tc)
        rect.origin.x = 0
        rect.size.width = tc.size.width
        return rect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y).insetBy(dx: -8, dy: -2)
    }

    /// An empty note gets a quiet prompt instead of a blank page. It disappears with the first keystroke.
    private func drawEmptyHint() {
        let body = font ?? .systemFont(ofSize: 16)
        let pad = textContainer?.lineFragmentPadding ?? 5
        let origin = NSPoint(x: textContainerOrigin.x + pad, y: textContainerOrigin.y)
        let title = NSAttributedString(string: "Start writing", attributes: [
            .font: NSFont.systemFont(ofSize: round(body.pointSize * 1.75), weight: .bold),
            .foregroundColor: NSColor.tertiaryLabelColor])
        title.draw(at: origin)
        let lines = ["# heading    - list    [ ] task    [[ link to a note", "⌘O find a note    ⇧⌘P every command"]
        var y = origin.y + title.size().height + 10
        for l in lines {
            let a = NSAttributedString(string: l, attributes: [
                .font: NSFont.systemFont(ofSize: max(12, body.pointSize - 2)),
                .foregroundColor: NSColor.tertiaryLabelColor])
            a.draw(at: NSPoint(x: origin.x, y: y))
            y += a.size().height + 4
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty { drawEmptyHint() }
        if !folds.isEmpty { drawFoldMarks(in: dirtyRect) }
        if vimOn { drawVimBlock(in: dirtyRect) }
        guard focusMode, let keep = focusRect() else { return }
        let veil = (backgroundColor.usingColorSpace(.deviceRGB) ?? backgroundColor).withAlphaComponent(0.72)
        veil.setFill()
        let full = bounds
        for r in [NSRect(x: full.minX, y: full.minY, width: full.width, height: keep.minY - full.minY),
                  NSRect(x: full.minX, y: keep.maxY, width: full.width, height: full.maxY - keep.maxY),
                  NSRect(x: full.minX, y: keep.minY, width: keep.minX - full.minX, height: keep.height),
                  NSRect(x: keep.maxX, y: keep.minY, width: full.maxX - keep.maxX, height: keep.height)] {
            let d = r.intersection(dirtyRect)
            if !d.isEmpty { d.fill(using: .sourceOver) }
        }
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        let before = focusMode ? focusRect() : nil
        let ranges = folds.isEmpty ? ranges : adjustSelectionForFolds(ranges, old: selectedRange())
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        if vimOn { syncVimCaret() }
        if focusMode {
            if let before { setNeedsDisplay(before.insetBy(dx: -2, dy: -2)) }
            if let after = focusRect(), after != before { setNeedsDisplay(visibleRect) }
        }
        if typewriter, !stillSelecting, NSEvent.pressedMouseButtons == 0 { centerCaret() }
    }

    func centerCaret() {
        guard typewriter, let lm = layoutManager, textContainer != nil, let sv = enclosingScrollView else { return }
        let sel = selectedRange()
        guard sel.length == 0 else { return }
        lm.ensureLayout(forCharacterRange: NSRange(sel.location, 0))
        let ns = string as NSString
        let rect: NSRect
        if sel.location >= ns.length, lm.extraLineFragmentTextContainer != nil {
            rect = lm.extraLineFragmentRect
        } else {
            let g = lm.glyphIndexForCharacter(at: min(sel.location, max(0, ns.length - 1)))
            rect = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil)
        }
        let caretY = rect.midY + textContainerOrigin.y
        let clip = sv.contentView
        let target = NSPoint(x: clip.bounds.origin.x, y: (caretY - clip.bounds.height / 2).rounded())
        if abs(target.y - clip.bounds.origin.y) > 1 {
            clip.scroll(to: target)
            sv.reflectScrolledClipView(clip)
        }
    }

    // MARK: Links

    func linkTarget(at i: Int) -> String? {
        guard let ts = textStorage, ts.length > 0 else { return nil }
        for j in [i, i - 1] where j >= 0 && j < ts.length {
            if let v = ts.attribute(.writerLink, at: j, effectiveRange: nil) as? String { return v }
        }
        return nil
    }

    private func index(for event: NSEvent) -> Int {
        characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
    }

    /// Whether syntax is hidden off the cursor line (live preview).
    var isLivePreview: () -> Bool = { false }

    var onAppearanceChange: (() -> Void)?
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearanceChange?()
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 1, foldClick(event) { return }
        // A click on a rendered formula or diagram opens its source for editing.
        if let lm = layoutManager as? MarkdownLayoutManager, event.clickCount == 1 {
            let p = convert(event.locationInWindow, from: nil)
            if let hit = lm.figureRects.first(where: { $0.rect.contains(p) }), hit.chars.location <= (textStorage?.length ?? 0) {
                setSelectedRange(hit.chars)
                return
            }
        }
        let i = index(for: event)
        if event.modifierFlags.contains(.command), let t = linkTarget(at: i) {
            onFollowLink(t)
            return
        }
        // In live preview, a rendered link (on a line you aren't editing) follows on a plain click.
        let plain = event.modifierFlags.intersection([.command, .shift, .option, .control]).isEmpty
        if plain, event.clickCount == 1, isLivePreview(), let t = linkTarget(at: i), linkUnderMouse(event, i),
           !onCaretLine(i) {
            onFollowLink(t)
            return
        }
        if !event.modifierFlags.contains(.shift), event.clickCount == 1, let box = checkbox(at: event) {
            toggleBox(box)
            return
        }
        super.mouseDown(with: event)
    }

    private func onCaretLine(_ i: Int) -> Bool {
        let ns = string as NSString
        let sel = selectedRange()
        let caretLine = ns.paragraphRange(for: NSRange(min(sel.location, ns.length), 0))
        return NSLocationInRange(min(i, ns.length), caretLine) || (i == ns.length && NSMaxRange(caretLine) == ns.length)
    }

    /// True when the point is actually over the link's glyphs, not just nearest to them.
    private func linkUnderMouse(_ event: NSEvent, _ i: Int) -> Bool {
        guard let lm = layoutManager, let tc = textContainer, let ts = textStorage else { return false }
        var p = convert(event.locationInWindow, from: nil)
        p.x -= textContainerOrigin.x
        p.y -= textContainerOrigin.y
        let g = lm.glyphIndex(for: p, in: tc, fractionOfDistanceThroughGlyph: nil)
        let ci = lm.characterIndexForGlyph(at: g)
        guard ci < ts.length, ts.attribute(.writerLink, at: ci, effectiveRange: nil) != nil else { return false }
        return lm.boundingRect(forGlyphRange: NSRange(location: g, length: 1), in: tc).insetBy(dx: -1, dy: -2).contains(p)
    }

    // MARK: Checkboxes (drawn by MarkdownLayoutManager in live preview)

    /// The "[ ]" under the mouse, if a drawn checkbox is there.
    private func checkbox(at event: NSEvent) -> NSRange? {
        guard let lm = layoutManager, let tc = textContainer, let ts = textStorage, ts.length > 0 else { return nil }
        var p = convert(event.locationInWindow, from: nil)
        p.x -= textContainerOrigin.x
        p.y -= textContainerOrigin.y
        let g = lm.glyphIndex(for: p, in: tc, fractionOfDistanceThroughGlyph: nil)
        let ci = lm.characterIndexForGlyph(at: g)
        guard ci < ts.length else { return nil }
        var box = NSRange(0, 0)
        let line = (ts.string as NSString).lineRange(for: NSRange(ci, 0))
        guard ts.attribute(.writerCheckbox, at: ci, longestEffectiveRange: &box, in: line) != nil, box.length == 3 else { return nil }
        let rect = lm.boundingRect(forGlyphRange: lm.glyphRange(forCharacterRange: box, actualCharacterRange: nil), in: tc)
        return rect.insetBy(dx: -4, dy: -3).contains(p) ? box : nil
    }

    private func toggleBox(_ box: NSRange) {
        let mark = NSRange(box.location + 1, 1)
        let checked = (string as NSString).substring(with: mark) != " "
        let sel = selectedRange()
        replace(mark, with: checked ? " " : "x")
        setSelectedRange(sel)
    }

    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        updateLinkCursor(event)
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        updateFoldHover(event)
        updateLinkCursor(event)
    }

    private func updateLinkCursor(_ event: NSEvent) {
        guard let window, event.modifierFlags.contains(.command) else { return }
        let p = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        guard bounds.contains(p) else { return }
        if linkTarget(at: characterIndexForInsertion(at: p)) != nil { NSCursor.pointingHand.set() }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        if let t = linkTarget(at: index(for: event)) {
            let item = NSMenuItem(title: "Open Link", action: #selector(openLinkFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = t
            menu.insertItem(item, at: 0)
            menu.insertItem(.separator(), at: 1)
        }
        return menu
    }

    @objc private func openLinkFromMenu(_ sender: NSMenuItem) {
        if let t = sender.representedObject as? String { onFollowLink(t) }
    }

    // MARK: [[ autocomplete

    private func wikiPartialRange() -> NSRange? {
        let sel = selectedRange()
        guard sel.length == 0 else { return nil }
        let ns = string as NSString
        let line = ns.lineRange(for: NSRange(sel.location, 0))
        let before = ns.substring(with: NSRange(line.location, sel.location - line.location)) as NSString
        let open = before.range(of: "[[", options: .backwards)
        guard open.location != NSNotFound else { return nil }
        let tail = before.substring(from: NSMaxRange(open))
        if tail.contains("]") || tail.contains("|") || tail.contains("#") { return nil }
        let start = line.location + NSMaxRange(open)
        return NSRange(start, sel.location - start)
    }

    override var rangeForUserCompletion: NSRange {
        wikiPartialRange() ?? super.rangeForUserCompletion
    }

    override func completions(forPartialWordRange r: NSRange, indexOfSelectedItem index: UnsafeMutablePointer<Int>) -> [String]? {
        guard wikiPartialRange() != nil else {
            return super.completions(forPartialWordRange: r, indexOfSelectedItem: index)
        }
        let q = (string as NSString).substring(with: r).lowercased()
        let names = Array(Set(noteNames())).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let prefix = names.filter { $0.lowercased().hasPrefix(q) }
        let inner = q.isEmpty ? [] : names.filter { !$0.lowercased().hasPrefix(q) && $0.lowercased().contains(q) }
        index.pointee = 0
        let all = prefix + inner
        return all.isEmpty ? nil : Array(all.prefix(60))
    }

    override func insertCompletion(_ word: String, forPartialWordRange r: NSRange, movement: Int, isFinal flag: Bool) {
        let inWiki = wikiPartialRange() != nil
        super.insertCompletion(word, forPartialWordRange: r, movement: movement, isFinal: flag)
        guard inWiki, flag, movement == NSTextMovement.return.rawValue || movement == NSTextMovement.tab.rawValue else { return }
        let ns = string as NSString
        let loc = selectedRange().location
        if loc + 2 <= ns.length, ns.substring(with: NSRange(loc, 2)) == "]]" {
            setSelectedRange(NSRange(loc + 2, 0))
        } else {
            insertText("]]", replacementRange: selectedRange())
        }
    }

    override func didChangeText() {
        super.didChangeText()
        if focusMode || (string as NSString).length <= 1 { setNeedsDisplay(visibleRect) }
        if typewriter { centerCaret() }
        let sel = selectedRange()
        guard sel.length == 0, sel.location >= 2 else { return }
        if (string as NSString).substring(with: NSRange(sel.location - 2, 2)) == "[[" {
            DispatchQueue.main.async { [weak self] in self?.complete(nil) }
        }
    }

    // MARK: Lists

    override func insertNewline(_ sender: Any?) {
        let ns = string as NSString
        let sel = selectedRange()
        let line = ns.lineRange(for: NSRange(sel.location, 0))
        var content = ns.substring(with: line)
        if content.hasSuffix("\n") { content.removeLast() }
        let c = content as NSString
        guard sel.length == 0,
              let m = Self.listRx.firstMatch(in: content, range: NSRange(0, c.length)),
              sel.location >= line.location + m.range.length else {
            super.insertNewline(sender); return
        }
        if m.range.length == c.length {
            // Empty item: end the list instead of continuing it.
            replace(NSRange(line.location, m.range.length), with: "")
            return
        }
        var next = c.substring(with: m.range(at: 1))
        if m.range(at: 3).location != NSNotFound, let n = Int(c.substring(with: m.range(at: 3))) {
            next += "\(n + 1)" + c.substring(with: m.range(at: 4))
        } else {
            next += c.substring(with: m.range(at: 2))
        }
        next += c.substring(with: m.range(at: 5))
        if m.range(at: 6).location != NSNotFound { next += "[ ] " }
        insertText("\n" + next, replacementRange: selectedRange())
    }

    // MARK: Indent, pairs, paste

    /// Line ranges covered by the selection (at least the caret's line).
    private func selectedLines() -> NSRange {
        let ns = string as NSString
        var r = selectedRange()
        // A selection ending at the start of a line doesn't include that line.
        if r.length > 0, NSMaxRange(r) > 0, ns.character(at: NSMaxRange(r) - 1) == 10 { r.length -= 1 }
        return ns.lineRange(for: r)
    }

    private func isListLine(_ line: String) -> Bool {
        Self.bulletRx.firstMatch(in: line, range: NSRange(0, (line as NSString).length)) != nil
    }

    /// Tab indents list items (or every selected line); ⇧Tab outdents. Elsewhere Tab types a tab.
    override func insertTab(_ sender: Any?) {
        let ns = string as NSString
        let lines = selectedLines()
        let text = ns.substring(with: lines)
        guard selectedRange().length > 0 || isListLine(text) else { super.insertTab(sender); return }
        shift(lines, by: 1)
    }

    override func insertBacktab(_ sender: Any?) { shift(selectedLines(), by: -1) }

    private func shift(_ lines: NSRange, by dir: Int) {
        let ns = string as NSString
        let text = ns.substring(with: lines)
        let sel = selectedRange()
        var parts = text.components(separatedBy: "\n")
        let trailing = text.hasSuffix("\n")
        if trailing { parts.removeLast() }
        var firstDelta = 0
        for (i, line) in parts.enumerated() {
            var out = line
            if dir > 0 {
                if !line.isEmpty { out = "\t" + line }
            } else if line.hasPrefix("\t") {
                out = String(line.dropFirst())
            } else {
                out = String(line.dropFirst(min(4, line.prefix { $0 == " " }.count)))
            }
            if i == 0 { firstDelta = (out as NSString).length - (line as NSString).length }
            parts[i] = out
        }
        let new = parts.joined(separator: "\n") + (trailing ? "\n" : "")
        replace(lines, with: new)
        let delta = (new as NSString).length - lines.length
        if sel.length == 0 {
            setSelectedRange(NSRange(max(lines.location, sel.location + firstDelta), 0))
        } else {
            setSelectedRange(NSRange(lines.location, max(0, lines.length + delta - (trailing ? 1 : 0))))
        }
    }

    private static let pairs: [String: String] = ["*": "*", "_": "_", "`": "`", "~": "~", "=": "=",
                                                    "(": ")", "[": "]", "\"": "\""]
    private static let closers: Set<String> = [")", "]"]

    override func insertText(_ text: Any, replacementRange: NSRange) {
        guard let s = text as? String, (s as NSString).length == 1, !hasMarkedText() else {
            super.insertText(text, replacementRange: replacementRange); return
        }
        let ns = string as NSString
        let r = replacementRange.location == NSNotFound ? selectedRange() : replacementRange
        // Typing a marker with text selected wraps the selection.
        if r.length > 0, let close = Self.pairs[s], !ns.substring(with: r).contains("\n") {
            let inner = ns.substring(with: r)
            replace(r, with: s + inner + close)
            setSelectedRange(NSRange(r.location + 1, (inner as NSString).length))
            return
        }
        if r.length == 0 {
            let next = r.location < ns.length ? ns.substring(with: NSRange(r.location, 1)) : ""
            // Typing a closer that's already there just steps over it.
            if Self.closers.contains(s), next == s {
                setSelectedRange(NSRange(r.location + 1, 0)); return
            }
            // Brackets auto-close when nothing word-like follows.
            if s == "(" || s == "[", next.isEmpty || next == " " || next == "\n" || next == ")" || next == "]" {
                super.insertText(s + Self.pairs[s]!, replacementRange: r)
                setSelectedRange(NSRange(r.location + 1, 0))
                return
            }
        }
        super.insertText(text, replacementRange: replacementRange)
    }

    override func deleteBackward(_ sender: Any?) {
        // Deleting an opening bracket right after it auto-closed removes both.
        let ns = string as NSString
        let r = selectedRange()
        if r.length == 0, r.location > 0, r.location < ns.length {
            let pair = ns.substring(with: NSRange(r.location - 1, 2))
            if pair == "()" || pair == "[]" { replace(NSRange(r.location - 1, 2), with: ""); return }
        }
        super.deleteBackward(sender)
    }

    /// Saves pasted or dropped file data into the vault; returns the name to link to.
    var saveAttachment: ((Data, String, String) -> String?)?
    /// Where Paste reads from (tests use a private pasteboard).
    var pasteboard: NSPasteboard = .general

    private static func imageData(from pb: NSPasteboard) -> Data? {
        if let png = pb.data(forType: .png) { return png }
        if let tiff = pb.data(forType: .tiff), let rep = NSBitmapImageRep(data: tiff) {
            return rep.representation(using: .png, properties: [:])
        }
        return nil
    }

    /// Copies files into attachments/ and inserts embeds (images) or links (other files).
    private func insertAttachments(_ urls: [URL], at range: NSRange) -> Bool {
        guard let save = saveAttachment else { return false }
        var parts: [String] = []
        for u in urls {
            guard let data = try? Data(contentsOf: u) else { continue }
            let ext = u.pathExtension.lowercased()
            guard let name = save(data, u.deletingPathExtension().lastPathComponent, ext) else { continue }
            parts.append(ImageCache.imageExtensions.contains(ext) ? "![[\(name)]]" : "[[\(name)]]")
        }
        guard !parts.isEmpty else { return false }
        replace(range, with: parts.joined(separator: "\n"))
        return true
    }

    private func pastedImageName() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return "Pasted image " + f.string(from: Date())
    }

    /// Pasting a URL over selected text turns the selection into a Markdown link.
    /// Pasting an image or copied image files saves them into attachments/ and embeds them.
    override func paste(_ sender: Any?) {
        let pb = pasteboard
        if let files = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !files.isEmpty, files.allSatisfy({ ImageCache.imageExtensions.contains($0.pathExtension.lowercased()) }),
           insertAttachments(files, at: selectedRange()) { return }
        if pb.string(forType: .string) == nil, let data = Self.imageData(from: pb),
           let name = saveAttachment?(data, pastedImageName(), "png") {
            replace(selectedRange(), with: "![[\(name)]]")
            return
        }
        let r = selectedRange()
        if r.length > 0, let raw = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.contains(" "), !raw.contains("\n"), let u = URL(string: raw), let scheme = u.scheme?.lowercased(),
           ["http", "https", "mailto"].contains(scheme) {
            let label = (string as NSString).substring(with: r)
            if !label.contains("\n") {
                replace(r, with: "[\(label)](\(raw))")
                return
            }
        }
        if pb === NSPasteboard.general { super.paste(sender) } else { _ = readSelection(from: pb) }
    }

    // MARK: Dropping files

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pb = sender.draggingPasteboard
        if (sender.draggingSource as AnyObject?) !== self,
           let files = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !files.isEmpty {
            let at = characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil))
            window?.makeFirstResponder(self)
            if insertAttachments(files, at: NSRange(location: at, length: 0)) { return true }
        }
        return super.performDragOperation(sender)
    }

    // MARK: Moving lines

    @objc func moveLineUp(_ sender: Any?) { moveLines(up: true) }
    @objc func moveLineDown(_ sender: Any?) { moveLines(up: false) }

    private func moveLines(up: Bool) {
        let ns = string as NSString
        let lines = selectedLines()
        let sel = selectedRange()
        if up {
            guard lines.location > 0 else { NSSound.beep(); return }
            let prev = ns.lineRange(for: NSRange(lines.location - 1, 0))
            var block = ns.substring(with: lines), other = ns.substring(with: prev)
            if !block.hasSuffix("\n") { block += "\n"; other.removeLast() }   // moving the last line
            replace(NSRange(prev.location, NSMaxRange(lines) - prev.location), with: block + other)
            setSelectedRange(NSRange(sel.location - prev.length, sel.length))
        } else {
            guard NSMaxRange(lines) < ns.length else { NSSound.beep(); return }
            let next = ns.lineRange(for: NSRange(NSMaxRange(lines), 0))
            var block = ns.substring(with: lines), other = ns.substring(with: next)
            if !other.hasSuffix("\n") { other += "\n"; block.removeLast() }   // swapping with the last line
            replace(NSRange(lines.location, NSMaxRange(next) - lines.location), with: other + block)
            setSelectedRange(NSRange(sel.location + (other as NSString).length, sel.length))
        }
    }

    // MARK: Formatting

    private func replace(_ r: NSRange, with s: String) {
        guard shouldChangeText(in: r, replacementString: s) else { return }
        replaceCharacters(in: r, with: s)
        didChangeText()
    }

    private func wrap(_ marker: String) {
        let ns = string as NSString
        let r = selectedRange()
        let ml = (marker as NSString).length
        if r.location >= ml, NSMaxRange(r) + ml <= ns.length,
           ns.substring(with: NSRange(r.location - ml, ml)) == marker,
           ns.substring(with: NSRange(NSMaxRange(r), ml)) == marker {
            let outer = NSRange(r.location - ml, r.length + 2 * ml)
            replace(outer, with: ns.substring(with: r))
            setSelectedRange(NSRange(outer.location, r.length))
            return
        }
        replace(r, with: marker + ns.substring(with: r) + marker)
        setSelectedRange(NSRange(r.location + ml, r.length))
    }

    @objc func toggleBold(_ sender: Any?) { wrap("**") }
    @objc func toggleItalic(_ sender: Any?) { wrap("*") }
    @objc func toggleStrikethrough(_ sender: Any?) { wrap("~~") }
    @objc func toggleHighlight(_ sender: Any?) { wrap("==") }
    @objc func toggleInlineCode(_ sender: Any?) { wrap("`") }

    @objc func insertWikiLink(_ sender: Any?) {
        let r = selectedRange()
        let sel = (string as NSString).substring(with: r)
        replace(r, with: "[[" + sel + "]]")
        setSelectedRange(sel.isEmpty ? NSRange(r.location + 2, 0) : NSRange(r.location + 2, (sel as NSString).length))
        if sel.isEmpty { complete(nil) }
    }

    @objc func toggleCheckbox(_ sender: Any?) {
        let ns = string as NSString
        let line = ns.lineRange(for: NSRange(selectedRange().location, 0))
        let content = ns.substring(with: line)
        let cr = NSRange(0, (content as NSString).length)
        let caret = selectedRange()
        if let m = Self.taskRx.firstMatch(in: content, range: cr) {
            let box = NSRange(line.location + m.range(at: 2).location, 1)
            let checked = ns.substring(with: box) != " "
            replace(box, with: checked ? " " : "x")
            setSelectedRange(caret)
        } else if let m = Self.bulletRx.firstMatch(in: content, range: cr) {
            replace(NSRange(line.location + m.range.length, 0), with: "[ ] ")
            setSelectedRange(NSRange(caret.location + 4, caret.length))
        } else {
            let indent = content.prefix { $0 == " " || $0 == "\t" }.utf16.count
            replace(NSRange(line.location + indent, 0), with: "- [ ] ")
            setSelectedRange(NSRange(caret.location + 6, caret.length))
        }
    }

    @objc func cycleHeading(_ sender: Any?) {
        let ns = string as NSString
        let line = ns.lineRange(for: NSRange(selectedRange().location, 0))
        let content = ns.substring(with: line)
        let hashes = content.prefix { $0 == "#" }.count
        let hasSpace = content.dropFirst(hashes).first == " "
        let level = (hashes > 0 && hasSpace) ? hashes : 0
        let prefixLen = level > 0 ? level + 1 : 0
        let next = level >= 6 ? 0 : level + 1
        let newPrefix = next == 0 ? "" : String(repeating: "#", count: next) + " "
        let caret = selectedRange()
        replace(NSRange(line.location, prefixLen), with: newPrefix)
        setSelectedRange(NSRange(max(line.location, caret.location + newPrefix.utf16.count - prefixLen), 0))
    }
}
