import AppKit

extension NSAttributedString.Key {
    /// "wiki:<target>" or "url:<href>" — followed with ⌘-click.
    static let writerLink = NSAttributedString.Key("WriterLink")
}

final class Theme {
    let size: CGFloat
    let body: NSFont
    let mono: NSFont
    let fenceLabel: NSFont
    let headings: [NSFont]
    let base: [NSAttributedString.Key: Any]
    let headingParagraphs: [NSParagraphStyle]
    let quoteParagraph: NSParagraphStyle
    let blankParagraph: NSParagraphStyle
    let codeBlock: [NSAttributedString.Key: Any]
    /// Lines of a block shown as a rendered figure: no height, characters hidden.
    let collapsed: [NSAttributedString.Key: Any]
    private var traitCache: [String: NSFont] = [:]

    static let codeBackground = NSColor(name: nil) { app in
        app.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.065) : NSColor(white: 0, alpha: 0.05)
    }
    static let markBackground = NSColor(name: nil) { app in
        app.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 1.0, green: 0.84, blue: 0.2, alpha: 0.24) : NSColor(srgbRed: 1.0, green: 0.86, blue: 0.2, alpha: 0.45)
    }
    static let quoteBar = NSColor(name: nil) { app in
        app.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 1, alpha: 0.22) : NSColor(white: 0, alpha: 0.18)
    }
    static let syntax = NSColor.tertiaryLabelColor
    static let accent = Palette.accent
    static let link = Palette.link

    init(size: CGFloat) {
        self.size = size
        body = Settings.font(size)
        mono = .monospacedSystemFont(ofSize: (size * 0.88).rounded(), weight: .regular)
        fenceLabel = .monospacedSystemFont(ofSize: (size * 0.72).rounded(), weight: .medium)
        let scale: [CGFloat] = [1.75, 1.45, 1.22, 1.08, 1.0, 0.94]
        let weight: [NSFont.Weight] = [.bold, .bold, .semibold, .semibold, .semibold, .semibold]
        headings = (0..<6).map { Settings.font((size * scale[$0]).rounded(), weight: weight[$0]) }

        let p = NSMutableParagraphStyle()
        p.lineSpacing = (size * Settings.spacing.factor).rounded()
        base = [.font: body, .foregroundColor: NSColor.textColor, .paragraphStyle: p]

        headingParagraphs = (0..<6).map { level in
            let h = p.mutableCopy() as! NSMutableParagraphStyle
            h.lineSpacing = (size * 0.2).rounded()
            h.paragraphSpacingBefore = (size * (level == 0 ? 1.5 : level == 1 ? 1.15 : 0.85)).rounded()
            h.paragraphSpacing = (size * 0.15).rounded()
            return h
        }

        let q = p.mutableCopy() as! NSMutableParagraphStyle
        q.firstLineHeadIndent = 18
        q.headIndent = 18
        quoteParagraph = q

        // Blank lines between paragraphs: about half a line, so Markdown's spacing doesn't look doubled.
        let b = NSMutableParagraphStyle()
        b.minimumLineHeight = (size * 0.7).rounded()
        b.maximumLineHeight = (size * 0.7).rounded()
        blankParagraph = b

        let c = NSMutableParagraphStyle()
        c.lineSpacing = 3
        c.firstLineHeadIndent = 14
        c.headIndent = 14
        c.tailIndent = -14
        codeBlock = [.font: mono, .foregroundColor: NSColor.textColor, .paragraphStyle: c, .writerCodeBlock: true]

        let z = NSMutableParagraphStyle()
        z.minimumLineHeight = 0.01
        z.maximumLineHeight = 0.01
        collapsed = [.font: NSFont.systemFont(ofSize: 0.5), .foregroundColor: NSColor.clear,
                     .paragraphStyle: z, .writerHidden: true]
    }

    func font(_ f: NSFont, adding t: NSFontDescriptor.SymbolicTraits) -> NSFont {
        let key = "\(f.fontName)|\(f.pointSize)|\(t.rawValue)"
        if let c = traitCache[key] { return c }
        let d = f.fontDescriptor.withSymbolicTraits(f.fontDescriptor.symbolicTraits.union(t))
        let r = NSFont(descriptor: d, size: f.pointSize) ?? f
        traitCache[key] = r
        return r
    }
}

/// Incremental Markdown styling. On each keystroke only the edited paragraph is restyled.
/// Code fences are tracked by position and shifted on edits; the file is rescanned for them only
/// when an edit touches a fence line. Large restyles run in small slices, on-screen text first,
/// so a multi-megabyte note never blocks typing.
final class MarkdownHighlighter: NSObject, NSTextStorageDelegate {
    var theme: Theme
    /// Returns the character range currently on screen, so restyles can start there.
    var visibleRange: (() -> NSRange?)?
    /// The editor's selection. Its lines show raw Markdown; every other line hides the syntax.
    var selection: (() -> NSRange)?
    /// Live preview: hide Markdown syntax away from the cursor. Off = show all syntax, dimmed.
    var livePreview = true
    /// Resolves an image link's target to a file, for inline images in live preview.
    var imageURL: ((String) -> URL?)?

    private var markers: [Int] = []        // line starts of fence lines, ascending
    private var markerTicks: [unichar] = []   // ` ~ or $ (a $$ math block)
    private(set) var fences: [NSRange] = []
    private var fenceChars: [unichar] = []   // per fence: ` ~ or $
    private var lastFenceOpen = false      // last fence runs to the end of the text
    private var generation = 0

    /// Text up to this size is styled in one go; beyond it, in slices of `slice` characters.
    private static let syncLimit = 60_000
    private static let slice = 30_000

    init(theme: Theme) { self.theme = theme }

    /// ICU compiles each regex on its first match (~40 ms in total), which would land on the first
    /// keystroke or note open. Run them all once at launch, off the main thread.
    /// The `---` … `---` block at the start of a note, if there is one (searched in the first 8 KB).
    static func frontMatter(_ ns: NSString) -> NSRange? {
        guard ns.length >= 7, ns.hasPrefix("---\n") || ns.hasPrefix("---\r\n") else { return nil }
        let limit = min(ns.length, 8192)
        var search = NSRange(location: 3, length: limit - 3)
        while true {
            let f = ns.range(of: "\n---", options: [], range: search)
            guard f.location != NSNotFound else { return nil }
            let after = NSMaxRange(f)
            if after == ns.length || ns.character(at: after) == 10 || ns.character(at: after) == 13 {
                return NSRange(location: 0, length: min(ns.length, after + 1))
            }
            search = NSRange(location: after, length: limit - after)
            if search.length <= 0 { return nil }
        }
    }

    static func warmUp() {
        let sample = "# a **b** *c* ~~d~~ ==e== `f` [[g|h]] [i](j.md) https://k.l #m\n- [x] n\n> o\n---\n"
        let r = NSRange(0, (sample as NSString).length)
        for rx in [heading, quote, blank, hr, list, bold, italic, strike, mark, code, table, tableRule, footnote, wiki, mdLink, autoURL, tag] {
            _ = rx.numberOfMatches(in: sample, range: r)
        }
    }

    private static func rx(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: o)
    }
    static let heading = rx(#"^((#{1,6})[ \t]+).*$"#, .anchorsMatchLines)   // 1: marker + space, 2: hashes
    static let quote   = rx(#"^((?:[ \t]*>)+[ \t]?).*$"#, .anchorsMatchLines)  // 1: the > markers
    static let blank   = rx(#"^[ \t]*$"#, .anchorsMatchLines)
    static let hr      = rx(#"^[ \t]*([-*_])(?:[ \t]*\1){2,}[ \t]*$"#, .anchorsMatchLines)
    static let list    = rx(#"^[ \t]*([-*+]|\d{1,9}[.)])[ \t]+(\[[ xX]\](?=[ \t]|$))?"#, .anchorsMatchLines)
    static let bold    = rx(#"(\*\*|__)(?=\S)(.+?)(?<=\S)\1"#)
    static let italic  = rx(#"(?<![*_\w\\])([*_])(?![*_\s])(.+?)(?<![*_\s\\])\1(?![*_\w])"#)
    static let strike  = rx(#"~~(?=\S)(.+?)(?<=\S)~~"#)
    static let mark    = rx(#"==(?=\S)(.+?)(?<=\S)=="#)
    static let code    = rx(#"`[^`\n]+`"#)
    static let table   = rx(#"^[ \t]*\|.*\|[ \t]*$"#, .anchorsMatchLines)
    static let tableRule = rx(#"^[ \t]*\|[ \t]*:?-{3,}:?[ \t]*(\|[ \t]*:?-{3,}:?[ \t]*)*\|?[ \t]*$"#, .anchorsMatchLines)
    static let footnote = rx(#"\[\^[^\]\s]+\](?!:)"#)
    static let wiki    = rx(#"!?\[\[([^\[\]\n]+)\]\]"#)
    static let mdLink  = rx(#"!?\[([^\[\]\n]*)\]\(([^()\s]+)(?:\s+"[^"\n]*")?\)"#)
    static let autoURL = rx(#"(?<![(<\w/])https?://[^\s<>()\[\]]*[^\s<>()\[\].,;:!?'"]"#)
    static let tag     = rx(#"(?<![\p{L}\p{N}_#&/])#[\p{L}_][\p{L}\p{N}_/-]*"#)

    // MARK: NSTextStorageDelegate

    func textStorage(_ ts: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions,
                     range edited: NSRange, changeInLength delta: Int) {
        guard mask.contains(.editedCharacters) else { return }
        let ns = ts.mutableString   // no copy; `ts.string` would copy the whole note each keystroke
        let oldEnd = NSMaxRange(edited) - delta    // end of the replaced text, in old positions
        // One character past the edit, so a newline typed mid-line also restyles the line it creates.
        let para = ns.paragraphRange(for: NSRange(edited.location, min(edited.length + 1, ns.length - edited.location)))

        // A fence line is affected if the edit overlaps it, its leading spaces, or the newline before it.
        // A large insertion (opening a note, a big paste) rescans fences outright: searching it three
        // times first would cost more than the scan itself.
        var touched = para.length > Self.syncLimit
            || markers.contains { $0 - 1 <= oldEnd && edited.location <= $0 + 6 }
        if !touched {
            touched = ns.range(of: "```", options: .literal, range: para).location != NSNotFound
                || ns.range(of: "~~~", options: .literal, range: para).location != NSNotFound
                || ns.range(of: "$$", options: .literal, range: para).location != NSNotFound
        }
        if touched {
            let before = fences
            scanFences(ns)
            if fences != before { restyle(ts) }
        } else {
            shiftFences(at: edited.location, by: delta, length: ns.length)
        }

        if para.length <= Self.syncLimit {
            apply(ts, ns, para)
        } else {
            // A large insertion (e.g. opening a note): give it plain body styling now, real styling in slices.
            ts.setAttributes(theme.base, range: para)
            restyle(ts)
        }
    }

    /// Restyles everything: synchronously for normal notes, in slices for very large ones.
    func highlightAll(_ ts: NSTextStorage) {
        let ns = ts.mutableString
        scanFences(ns)
        if ns.length <= Self.syncLimit * 4 {
            generation += 1
            ts.beginEditing()
            apply(ts, ns, NSRange(0, ns.length))
            ts.endEditing()
        } else {
            ts.beginEditing()
            ts.setAttributes(theme.base, range: NSRange(0, ns.length))
            ts.endEditing()
            restyle(ts)
        }
    }

    /// Schedules a full restyle outside the current edit: the visible text first, then the whole
    /// document in slices, yielding to the run loop between slices. A newer restyle cancels this one.
    private func restyle(_ ts: NSTextStorage) {
        generation += 1
        let gen = generation
        DispatchQueue.main.async { [weak self, weak ts] in
            guard let self, let ts, gen == self.generation else { return }
            let ns = ts.mutableString
            if ns.length <= Self.syncLimit * 4 {
                ts.beginEditing()
                self.apply(ts, ns, NSRange(0, ns.length))
                ts.endEditing()
                return
            }
            if let v = self.visibleRange?() {
                let r = NSIntersectionRange(v, NSRange(0, ns.length))
                if r.length > 0 { self.styleSlice(ts, ns.paragraphRange(for: r)) }
            }
            self.continueRestyle(ts, gen, from: 0)
        }
    }

    private func continueRestyle(_ ts: NSTextStorage, _ gen: Int, from start: Int) {
        guard gen == generation else { return }
        let ns = ts.mutableString
        guard start < ns.length else { return }
        let r = ns.paragraphRange(for: NSRange(start, min(Self.slice, ns.length - start)))
        styleSlice(ts, r)
        let next = NSMaxRange(r)
        // asyncAfter rather than async: lets the run loop handle input between slices.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.001) { [weak self, weak ts] in
            guard let self, let ts else { return }
            self.continueRestyle(ts, gen, from: next)
        }
    }

    private func styleSlice(_ ts: NSTextStorage, _ r: NSRange) {
        ts.beginEditing()
        apply(ts, ts.mutableString, r)
        ts.endEditing()
    }

    /// Restyles the paragraphs around `ranges` now (e.g. the lines the cursor left and entered).
    func refresh(_ ts: NSTextStorage, _ ranges: [NSRange]) {
        let ns = ts.mutableString
        ts.beginEditing()
        for r in ranges {
            let loc = min(max(0, r.location), ns.length)
            let c = NSRange(loc, min(max(0, r.length), ns.length - loc))
            var para = ns.paragraphRange(for: c)
            // A math block or diagram shows as source or as a picture as a whole.
            for (i, f) in fences.enumerated() where figureKind(i, ns) != nil && NSIntersectionRange(f, para).length > 0 {
                para = NSUnionRange(para, f)
            }
            if para.length <= Self.syncLimit { apply(ts, ns, para) }
        }
        ts.endEditing()
    }

    // MARK: Fences

    /// Finds fence lines (``` or ~~~ after at most 3 spaces/tabs) in one pass over the UTF-16 text,
    /// read in blocks, then pairs them into fenced ranges.
    private func scanFences(_ ns: NSString) {
        var found: [(Int, unichar)] = []
        let n = ns.length
        let block = 1 << 16
        var buf = [unichar](repeating: 0, count: block)
        var lineStart = 0, atStart = true, spaces = 0, run: unichar = 0, runLen = 0
        var pos = 0
        while pos < n {
            let len = min(block, n - pos)
            buf.withUnsafeMutableBufferPointer { b in
                ns.getCharacters(b.baseAddress!, range: NSRange(pos, len))
                for k in 0..<len {
                    let c = b[k]
                    if c == 10 || c == 13 || c == 0x2028 || c == 0x2029 {
                        lineStart = pos + k + 1; atStart = true; spaces = 0; runLen = 0
                    } else if atStart {
                        if runLen > 0 {
                            if c == run { runLen += 1 } else { atStart = false }
                            if runLen == (run == 36 ? 2 : 3) { found.append((lineStart, run)); atStart = false }
                        } else if (c == 32 || c == 9) && spaces < 3 {
                            spaces += 1
                        } else if c == 96 || c == 126 || c == 36 {   // ` ~ $
                            run = c; runLen = 1
                        } else {
                            atStart = false
                        }
                    }
                }
            }
            pos += len
        }
        found.sort { $0.0 < $1.0 }
        // A math block's fence is a line holding only "$$".
        found.removeAll { pos, ch in
            ch == 36 && ns.substring(with: ns.lineRange(for: NSRange(pos, 0))).trimmingCharacters(in: .whitespacesAndNewlines) != "$$"
        }
        markers = found.map(\.0)
        markerTicks = found.map(\.1)

        var res: [NSRange] = []
        var chars: [unichar] = []
        var open = -1, openTick: unichar = 96
        for (pos, tick) in found {
            if open < 0 {
                open = pos; openTick = tick
            } else if tick == openTick {
                let end = NSMaxRange(ns.lineRange(for: NSRange(pos, 0)))
                res.append(NSRange(open, end - open))
                chars.append(tick)
                open = -1
            }
        }
        lastFenceOpen = open >= 0
        if open >= 0 { res.append(NSRange(open, ns.length - open)); chars.append(openTick) }
        fences = res
        fenceChars = chars
    }

    /// Moves fence positions after an edit that didn't touch any fence line.
    private func shiftFences(at loc: Int, by delta: Int, length: Int) {
        guard delta != 0 else { return }
        for i in markers.indices where markers[i] > loc { markers[i] += delta }
        for i in fences.indices {
            if fences[i].location > loc { fences[i].location += delta }
            else if NSMaxRange(fences[i]) > loc { fences[i].length += delta }
        }
        if lastFenceOpen, let last = fences.indices.last {
            fences[last].length = length - fences[last].location
        }
    }

    // MARK: Styling

    private func apply(_ ts: NSTextStorage, _ ns: NSString, _ r: NSRange) {
        guard r.length > 0 else { return }
        // Match against a copy of just this range: cheap, and regexes never index the whole note.
        let sub = ns.substring(with: r)
        let subRange = NSRange(0, (sub as NSString).length)
        let t = theme
        let syn = Theme.syntax
        ts.setAttributes(t.base, range: r)

        // Lines touched by the selection show their syntax; the rest hide it.
        var active = NSRange(NSNotFound, 0)
        if !livePreview {
            active = NSRange(0, ns.length + 1)
        } else if let sel = selection?(), sel.location != NSNotFound, sel.location <= ns.length {
            active = ns.paragraphRange(for: NSRange(sel.location, min(sel.length, ns.length - sel.location)))
            if active.length == 0 { active.length = 1 }   // empty last line
        }
        func isActive(_ x: NSRange) -> Bool { active.location != NSNotFound && NSLocationInRange(x.location, active) }
        let sel = selection?() ?? NSRange(NSNotFound, 0)
        /// The selection touches `x`: show that block as source.
        func editing(_ x: NSRange) -> Bool {
            !livePreview || (sel.location != NSNotFound && (NSLocationInRange(sel.location, x) || NSIntersectionRange(sel, x).length > 0))
        }
        /// Syntax characters: dimmed on active lines, hidden elsewhere.
        func syntax(_ x: NSRange) {
            guard x.length > 0, x.location != NSNotFound else { return }
            if isActive(x) {
                ts.addAttribute(.foregroundColor, value: syn, range: x)
            } else {
                ts.addAttribute(.writerHidden, value: true, range: x)
            }
        }
        func each(_ rx: NSRegularExpression, _ body: (NSTextCheckingResult) -> Void) {
            rx.enumerateMatches(in: sub, options: [], range: subRange) { m, _, _ in
                if let m { body(m.adjustingRanges(offset: r.location)) }
            }
        }
        func trait(_ tr: NSFontDescriptor.SymbolicTraits, _ range: NSRange) {
            ts.enumerateAttribute(.font, in: range) { v, sub, _ in
                if let f = v as? NSFont { ts.addAttribute(.font, value: t.font(f, adding: tr), range: sub) }
            }
        }
        func ends(_ m: NSTextCheckingResult, _ len: Int) {
            syntax(NSRange(m.range.location, len))
            syntax(NSRange(NSMaxRange(m.range) - len, len))
        }

        each(Self.blank) { m in
            // The blank line's own paragraph: its characters plus the newline after it.
            let end = NSMaxRange(m.range)
            guard end < ns.length, !isActive(m.range) else { return }
            ts.addAttribute(.paragraphStyle, value: t.blankParagraph, range: NSRange(m.range.location, end + 1 - m.range.location))
        }
        each(Self.heading) { m in
            let level = m.range(at: 2).length
            ts.addAttributes([.font: t.headings[level - 1], .paragraphStyle: t.headingParagraphs[level - 1]], range: m.range)
            syntax(m.range(at: 1))
        }
        each(Self.quote) { m in
            ts.addAttributes([.foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: t.quoteParagraph,
                              .writerQuote: true], range: m.range)
            syntax(m.range(at: 1))
        }
        each(Self.hr) { m in
            if isActive(m.range) {
                ts.addAttribute(.foregroundColor, value: syn, range: m.range)
            } else {
                ts.addAttributes([.foregroundColor: NSColor.clear, .writerRule: true], range: m.range)
            }
        }
        each(Self.list) { m in
            let marker = m.range(at: 1)
            let box = m.range(at: 2)
            let active = isActive(m.range)
            if box.location != NSNotFound {
                let checked = ns.substring(with: box).lowercased().contains("x")
                if active {
                    ts.addAttribute(.foregroundColor, value: Theme.accent, range: NSRange(marker.location, NSMaxRange(box) - marker.location))
                } else {
                    ts.addAttribute(.writerHidden, value: true, range: NSRange(marker.location, box.location - marker.location))
                    ts.addAttributes([.foregroundColor: NSColor.clear, .writerCheckbox: checked], range: box)
                    // Widen "[ ]" a little so the drawn box doesn't crowd the text after it.
                    ts.addAttribute(.kern, value: (t.size * 0.3).rounded(), range: NSRange(NSMaxRange(box) - 1, 1))
                }
                if checked {
                    let line = ns.lineRange(for: m.range)
                    var start = NSMaxRange(box)
                    while start < NSMaxRange(line), [32, 9].contains(ns.character(at: start)) { start += 1 }
                    let rest = NSRange(start, NSMaxRange(line) - start)
                    ts.addAttributes([.foregroundColor: NSColor.secondaryLabelColor,
                                      .strikethroughStyle: NSUnderlineStyle.single.rawValue], range: rest)
                }
            } else if !active, marker.length == 1, [45, 42, 43].contains(ns.character(at: marker.location)) {
                ts.addAttributes([.foregroundColor: NSColor.clear, .writerBullet: true], range: marker)
            } else {
                ts.addAttribute(.foregroundColor, value: active ? Theme.accent : NSColor.secondaryLabelColor, range: marker)
            }
        }
        each(Self.bold) { m in trait(.bold, m.range); ends(m, m.range(at: 1).length) }
        each(Self.italic) { m in trait(.italic, m.range); ends(m, 1) }
        each(Self.strike) { m in
            ts.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: m.range)
            ends(m, 2)
        }
        each(Self.mark) { m in
            ts.addAttribute(.writerMark, value: true, range: m.range)
            ends(m, 2)
        }
        each(Self.tag) { m in
            ts.addAttributes([.foregroundColor: Theme.accent, .writerLink: "tag:" + ns.substring(with: m.range)], range: m.range)
        }
        each(Self.autoURL) { m in
            ts.addAttributes([.foregroundColor: Theme.link,
                              .underlineStyle: NSUnderlineStyle.single.rawValue,
                              .writerLink: "url:" + ns.substring(with: m.range)], range: m.range)
        }
        each(Self.mdLink) { m in
            let text = m.range(at: 1)
            ts.addAttributes([.foregroundColor: syn, .writerLink: "url:" + ns.substring(with: m.range(at: 2))], range: m.range)
            ts.addAttribute(.foregroundColor, value: Theme.link, range: text)
            guard ns.character(at: m.range.location) != 33 else { return }   // leave ![images] as written
            syntax(NSRange(m.range.location, text.location - m.range.location))
            syntax(NSRange(NSMaxRange(text), NSMaxRange(m.range) - NSMaxRange(text)))
        }
        each(Self.wiki) { m in
            let inner = m.range(at: 1)
            let target = ns.substring(with: inner)
            ts.addAttributes([.foregroundColor: syn, .writerLink: "wiki:" + target], range: m.range)
            var shown = inner
            let bar = (target as NSString).range(of: "|")
            if bar.location != NSNotFound {
                shown = NSRange(inner.location + bar.location + 1, inner.length - bar.location - 1)
                syntax(NSRange(inner.location, bar.location + 1))
            }
            ts.addAttribute(.foregroundColor, value: Theme.accent, range: shown)
            syntax(NSRange(m.range.location, inner.location - m.range.location))
            syntax(NSRange(NSMaxRange(inner), 2))
        }
        // Tables: monospaced so columns line up; pipes and the header rule are quiet.
        each(Self.table) { m in
            ts.addAttribute(.font, value: t.mono, range: m.range)
            let line = ns.substring(with: m.range) as NSString
            var i = 0
            while i < line.length {
                if line.character(at: i) == 124 {   // |
                    ts.addAttribute(.foregroundColor, value: syn, range: NSRange(m.range.location + i, 1))
                }
                i += 1
            }
        }
        each(Self.tableRule) { m in
            ts.addAttributes([.font: t.mono, .foregroundColor: syn], range: m.range)
        }
        each(Self.footnote) { m in
            ts.addAttributes([.foregroundColor: Theme.accent,
                              .font: NSFont.systemFont(ofSize: (t.size * 0.75).rounded(), weight: .medium),
                              .baselineOffset: (t.size * 0.3).rounded()], range: m.range)
        }
        // Raw HTML tags: quiet, like other syntax (but never hidden: they are the content).
        if sub.contains("<") {
            each(Self.htmlTag) { m in ts.addAttribute(.foregroundColor, value: syn, range: m.range) }
        }
        if sub.contains("$") {
            each(Self.lineMath) { m in
                let line = ns.lineRange(for: m.range)
                let req = figureRequest(.blockMath, ns.substring(with: m.range(at: 1)))
                if !editing(line), let fig = FigureRenderer.shared.figure(req) {
                    collapse(ts, ns, line, in: r, key: req.key, height: fig.size.height)
                } else {
                    ts.addAttribute(.font, value: t.mono, range: m.range)
                    syntax(NSRange(m.range(at: 1).location - 2, 2))
                    syntax(NSRange(NSMaxRange(m.range(at: 1)), 2))
                }
            }
            each(Self.inlineMath) { m in
                guard ts.attribute(.writerFigure, at: m.range.location, effectiveRange: nil) == nil else { return }
                let req = figureRequest(.inlineMath, ns.substring(with: m.range(at: 1)))
                if !isActive(m.range), let fig = FigureRenderer.shared.figure(req) {
                    // Keep the first "$" as a transparent placeholder as wide as the formula; hide the rest.
                    let first = NSRange(m.range.location, 1)
                    let font = (ts.attribute(.font, at: m.range.location, effectiveRange: nil) as? NSFont) ?? t.body
                    let w = ("$" as NSString).size(withAttributes: [.font: font]).width
                    ts.addAttribute(.writerHidden, value: true, range: NSRange(m.range.location + 1, m.range.length - 1))
                    ts.addAttributes([.foregroundColor: NSColor.clear, .kern: fig.size.width - w,
                                      .writerInlineFigure: req.key], range: first)
                } else {
                    ts.addAttribute(.foregroundColor, value: Theme.accent, range: m.range(at: 1))
                    syntax(NSRange(m.range.location, 1))
                    syntax(NSRange(NSMaxRange(m.range) - 1, 1))
                }
            }
        }
        each(Self.code) { m in
            ts.removeAttribute(.writerInlineFigure, range: m.range)
            ts.removeAttribute(.kern, range: m.range)
            ts.addAttributes([.font: t.mono, .foregroundColor: NSColor.textColor], range: m.range)
            ts.removeAttribute(.writerLink, range: m.range)
            ts.removeAttribute(.strikethroughStyle, range: m.range)
            ts.removeAttribute(.writerHidden, range: m.range)
            ts.addAttribute(.writerCodeSpan, value: true, range: NSRange(m.range.location + 1, m.range.length - 2))
            ends(m, 1)
        }
        // Inline images (live preview, off the cursor line): the link text is hidden and the
        // paragraph gets room below it, where the layout manager draws the picture.
        if livePreview, let resolve = imageURL, sub.contains("![") {
            var extra: [Int: CGFloat] = [:]   // paragraph start → space to add
            func image(_ m: NSTextCheckingResult, _ target: String) {
                guard ns.character(at: m.range.location) == 33, !isActive(m.range),   // "!"
                      ImageCache.imageExtensions.contains(((target.components(separatedBy: "|")[0]) as NSString).pathExtension.lowercased()),
                      let u = resolve(target), let size = ImageCache.displaySize(u) else { return }
                ts.addAttributes([.writerHidden: true, .writerImage: u], range: m.range)
                ts.removeAttribute(.writerLink, range: m.range)
                let p = ns.paragraphRange(for: NSRange(m.range.location, 0)).location
                extra[p, default: 0] += size.height + 14
            }
            each(Self.wiki) { m in image(m, ns.substring(with: m.range(at: 1))) }
            each(Self.mdLink) { m in image(m, ns.substring(with: m.range(at: 2))) }
            for (p, add) in extra {
                let para = NSIntersectionRange(ns.paragraphRange(for: NSRange(p, 0)), r)
                guard para.length > 0 else { continue }
                let style = ((ts.attribute(.paragraphStyle, at: para.location, effectiveRange: nil) as? NSParagraphStyle)
                             ?? NSParagraphStyle.default).mutableCopy() as! NSMutableParagraphStyle
                style.paragraphSpacing += add
                ts.addAttribute(.paragraphStyle, value: style, range: para)
            }
        }
        for (i, f) in fences.enumerated() {
            let overlap = NSIntersectionRange(f, r)
            guard overlap.length > 0 else { continue }
            if let kind = figureKind(i, ns), !editing(f) {
                let req = figureRequest(kind, fenceBody(f, ns))
                if !req.source.isEmpty, let fig = FigureRenderer.shared.figure(req) {
                    collapse(ts, ns, f, in: r, key: req.key, height: fig.size.height)
                    continue
                }
            }
            ts.setAttributes(t.codeBlock, range: overlap)
            let open = ns.lineRange(for: NSRange(f.location, 0))
            fenceLine(open, label: true)
            let closed = !(lastFenceOpen && i == fences.count - 1)
            if closed, NSMaxRange(f) > 0 {
                let close = ns.lineRange(for: NSRange(NSMaxRange(f) - 1, 0))
                if close.location != open.location { fenceLine(close, label: false) }
            }
        }

        // YAML front matter at the very top: quiet, monospaced, never parsed as Markdown.
        if r.location < 8192, let fm = Self.frontMatter(ns) {
            let overlap = NSIntersectionRange(fm, r)
            if overlap.length > 0 {
                ts.setAttributes([.font: t.fenceLabel.withSize((t.size * 0.82).rounded()),
                                  .foregroundColor: NSColor.secondaryLabelColor,
                                  .paragraphStyle: t.base[.paragraphStyle] as Any], range: overlap)
            }
        }

        /// A ``` line: the marker is hidden off the cursor line; the language name stays as a small label.
        func fenceLine(_ line: NSRange, label: Bool) {
            guard NSIntersectionRange(line, r).length > 0 else { return }
            var i = line.location
            let end = NSMaxRange(line)
            while i < end, [32, 9].contains(ns.character(at: i)) { i += 1 }
            let c = i < end ? ns.character(at: i) : 0
            while i < end, ns.character(at: i) == c { i += 1 }
            let marker = NSRange(line.location, i - line.location)
            if isActive(line) {
                ts.addAttribute(.foregroundColor, value: syn, range: NSRange(line.location, end - line.location))
            } else {
                ts.addAttribute(.writerHidden, value: true, range: marker)
                if label, i < end {
                    ts.addAttributes([.font: t.fenceLabel, .foregroundColor: NSColor.tertiaryLabelColor],
                                     range: NSRange(i, end - i))
                }
            }
        }
    }
}

// MARK: Figures (math and diagrams)

extension MarkdownHighlighter {
    static let inlineMath = rx(#"(?<![\\$\w])\$(?=[^\s$])([^$\n]+?)(?<=[^\s\\])\$(?![\w$])"#)
    static let htmlTag = rx(#"</?[A-Za-z][A-Za-z0-9-]*(?:\s[^<>\n]*)?/?>|<!--.*?-->"#)
    static let lineMath = rx(#"^[ \t]*\$\$(?=\S)([^\n]+?)\$\$[ \t]*$"#, .anchorsMatchLines)

    /// What fence `i` renders as, if anything: a $$ block or a ```mermaid fence.
    func figureKind(_ i: Int, _ ns: NSString) -> FigureRenderer.Kind? {
        guard i < fenceChars.count, !(lastFenceOpen && i == fences.count - 1) else { return nil }
        if fenceChars[i] == 36 { return .blockMath }
        guard fenceChars[i] == 96 else { return nil }
        let first = ns.lineRange(for: NSRange(fences[i].location, 0))
        let info = ns.substring(with: first).trimmingCharacters(in: CharacterSet(charactersIn: "`~ \t\r\n")).lowercased()
        return info.hasPrefix("mermaid") ? .mermaid : nil
    }

    /// The text between a fence's first and last lines.
    func fenceBody(_ f: NSRange, _ ns: NSString) -> String {
        let first = ns.lineRange(for: NSRange(f.location, 0))
        let last = ns.lineRange(for: NSRange(max(f.location, NSMaxRange(f) - 1), 0))
        guard NSMaxRange(first) <= last.location else { return "" }
        return ns.substring(with: NSRange(NSMaxRange(first), last.location - NSMaxRange(first)))
    }

    func figureRequest(_ kind: FigureRenderer.Kind, _ source: String) -> FigureRenderer.Request {
        let dark = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let size = kind == .mermaid ? (theme.size * 0.85).rounded() : theme.size
        return .init(kind: kind, source: source.trimmingCharacters(in: .whitespacesAndNewlines), dark: dark, size: size)
    }

    /// Shows `block` (whole lines) as a rendered figure: every line collapses, and the last one
    /// leaves room below for the picture, which the layout manager draws.
    func collapse(_ ts: NSTextStorage, _ ns: NSString, _ block: NSRange, in r: NSRange, key: String, height: CGFloat) {
        let overlap = NSIntersectionRange(block, r)
        guard overlap.length > 0 else { return }
        ts.setAttributes(theme.collapsed, range: overlap)
        let lastLine = ns.lineRange(for: NSRange(max(block.location, NSMaxRange(block) - 1), 0))
        let tail = NSIntersectionRange(lastLine, overlap)
        guard tail.length > 0 else { return }
        // The last line keeps a (tiny) natural height: a maximum line height would also cap the spacing.
        let style = NSMutableParagraphStyle()
        style.paragraphSpacingBefore = 4
        style.paragraphSpacing = height + 14
        ts.addAttributes([.paragraphStyle: style, .writerFigure: key], range: tail)
    }
}
