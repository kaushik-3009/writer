import AppKit

extension NSAttributedString.Key {
    /// "wiki:<target>" or "url:<href>" — followed with ⌘-click.
    static let writerLink = NSAttributedString.Key("WriterLink")
}

final class Theme {
    let size: CGFloat
    let body: NSFont
    let mono: NSFont
    let headings: [NSFont]
    let base: [NSAttributedString.Key: Any]
    let headingParagraph: NSParagraphStyle
    let codeBlock: [NSAttributedString.Key: Any]
    private var traitCache: [String: NSFont] = [:]

    static let codeBackground = NSColor(name: nil) { app in
        app.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.07) : NSColor(white: 0, alpha: 0.045)
    }
    static let markBackground = NSColor(name: nil) { app in
        NSColor.systemYellow.withAlphaComponent(app.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? 0.3 : 0.4)
    }
    static let syntax = NSColor.tertiaryLabelColor
    static let accent = NSColor.controlAccentColor
    static let link = NSColor.linkColor

    init(size: CGFloat) {
        self.size = size
        body = .systemFont(ofSize: size)
        mono = .monospacedSystemFont(ofSize: (size * 0.9).rounded(), weight: .regular)
        headings = [1.7, 1.45, 1.25, 1.12, 1.04, 1.0].map { .systemFont(ofSize: (size * $0).rounded(), weight: .bold) }
        let p = NSMutableParagraphStyle()
        p.lineSpacing = (size * 0.3).rounded()
        let h = p.mutableCopy() as! NSMutableParagraphStyle
        h.paragraphSpacingBefore = (size * 0.5).rounded()
        headingParagraph = h
        let c = NSMutableParagraphStyle()
        c.lineSpacing = 2
        base = [.font: body, .foregroundColor: NSColor.textColor, .paragraphStyle: p]
        codeBlock = [.font: mono, .foregroundColor: NSColor.textColor, .backgroundColor: Theme.codeBackground, .paragraphStyle: c]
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

/// Incremental Markdown styling. On each keystroke only the edited paragraph is restyled;
/// the whole document is restyled only when the set of code fences changes.
final class MarkdownHighlighter: NSObject, NSTextStorageDelegate {
    var theme: Theme
    private var fences: [NSRange] = []
    private var fenceSignature = 0
    private var fullPassScheduled = false

    init(theme: Theme) { self.theme = theme }

    private static func rx(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: o)
    }
    static let heading = rx(#"^(#{1,6})[ \t]+.*$"#, .anchorsMatchLines)
    static let quote   = rx(#"^[ \t]*(>+).*$"#, .anchorsMatchLines)
    static let hr      = rx(#"^[ \t]*([-*_])(?:[ \t]*\1){2,}[ \t]*$"#, .anchorsMatchLines)
    static let list    = rx(#"^[ \t]*([-*+]|\d{1,9}[.)])[ \t]+(\[[ xX]\](?=[ \t]|$))?"#, .anchorsMatchLines)
    static let bold    = rx(#"(\*\*|__)(?=\S)(.+?)(?<=\S)\1"#)
    static let italic  = rx(#"(?<![*_\w\\])([*_])(?![*_\s])(.+?)(?<![*_\s\\])\1(?![*_\w])"#)
    static let strike  = rx(#"~~(?=\S)(.+?)(?<=\S)~~"#)
    static let mark    = rx(#"==(?=\S)(.+?)(?<=\S)=="#)
    static let code    = rx(#"`[^`\n]+`"#)
    static let wiki    = rx(#"!?\[\[([^\[\]\n]+)\]\]"#)
    static let mdLink  = rx(#"!?\[([^\[\]\n]*)\]\(([^()\s]+)(?:\s+"[^"\n]*")?\)"#)
    static let autoURL = rx(#"(?<![(<\w/])https?://[^\s<>()\[\]]*[^\s<>()\[\].,;:!?'"]"#)
    static let tag     = rx(#"(?<![\p{L}\p{N}_#&/])#[\p{L}_][\p{L}\p{N}_/-]*"#)
    static let fence   = rx(#"^[ \t]{0,3}(```|~~~)"#, .anchorsMatchLines)

    // MARK: NSTextStorageDelegate

    func textStorage(_ ts: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions,
                     range edited: NSRange, changeInLength delta: Int) {
        guard mask.contains(.editedCharacters) else { return }
        let str = ts.string
        let ns = str as NSString
        let (newFences, sig) = Self.scanFences(str, ns)
        fences = newFences
        let para = ns.paragraphRange(for: edited)
        if sig != fenceSignature || (para.length > 0 && Self.fence.firstMatch(in: str, range: para) != nil) {
            fenceSignature = sig
            // Attribute changes outside the edited range must happen outside processEditing.
            if !fullPassScheduled {
                fullPassScheduled = true
                DispatchQueue.main.async { [weak self, weak ts] in
                    guard let self, let ts else { return }
                    self.fullPassScheduled = false
                    self.highlightAll(ts)
                }
            }
        }
        apply(ts, str, ns, para)
    }

    func highlightAll(_ ts: NSTextStorage) {
        let str = ts.string
        let ns = str as NSString
        (fences, fenceSignature) = Self.scanFences(str, ns)
        ts.beginEditing()
        apply(ts, str, ns, NSRange(0, ns.length))
        ts.endEditing()
    }

    private static func scanFences(_ str: String, _ ns: NSString) -> ([NSRange], Int) {
        if ns.range(of: "```").location == NSNotFound && ns.range(of: "~~~").location == NSNotFound { return ([], 0) }
        var res: [NSRange] = []
        var openStart = -1, openMarker = "", count = 0
        for m in fence.matches(in: str, range: NSRange(0, ns.length)) {
            count += 1
            let marker = ns.substring(with: m.range(at: 1))
            if openStart < 0 {
                openStart = m.range.location; openMarker = marker
            } else if marker == openMarker {
                let end = NSMaxRange(ns.lineRange(for: NSRange(m.range.location, 0)))
                res.append(NSRange(openStart, end - openStart))
                openStart = -1
            }
        }
        if openStart >= 0 { res.append(NSRange(openStart, ns.length - openStart)) }
        return (res, count &* 31 &+ res.count)
    }

    // MARK: Styling

    private func apply(_ ts: NSTextStorage, _ str: String, _ ns: NSString, _ r: NSRange) {
        guard r.length > 0 else { return }
        let t = theme
        let syn = Theme.syntax
        ts.setAttributes(t.base, range: r)

        func each(_ rx: NSRegularExpression, _ body: (NSTextCheckingResult) -> Void) {
            rx.enumerateMatches(in: str, options: [], range: r) { m, _, _ in if let m { body(m) } }
        }
        func trait(_ tr: NSFontDescriptor.SymbolicTraits, _ range: NSRange) {
            ts.enumerateAttribute(.font, in: range) { v, sub, _ in
                if let f = v as? NSFont { ts.addAttribute(.font, value: t.font(f, adding: tr), range: sub) }
            }
        }
        func dimEnds(_ m: NSTextCheckingResult, _ len: Int) {
            ts.addAttribute(.foregroundColor, value: syn, range: NSRange(m.range.location, len))
            ts.addAttribute(.foregroundColor, value: syn, range: NSRange(NSMaxRange(m.range) - len, len))
        }

        each(Self.heading) { m in
            let level = m.range(at: 1).length
            ts.addAttributes([.font: t.headings[level - 1], .paragraphStyle: t.headingParagraph], range: m.range)
            ts.addAttribute(.foregroundColor, value: syn, range: m.range(at: 1))
        }
        each(Self.quote) { m in
            ts.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: m.range)
            trait(.italic, m.range)
            ts.addAttribute(.foregroundColor, value: syn, range: m.range(at: 1))
        }
        each(Self.hr) { m in ts.addAttribute(.foregroundColor, value: syn, range: m.range) }
        each(Self.list) { m in
            ts.addAttribute(.foregroundColor, value: Theme.accent, range: m.range(at: 1))
            let box = m.range(at: 2)
            guard box.location != NSNotFound else { return }
            ts.addAttribute(.foregroundColor, value: Theme.accent, range: box)
            if ns.substring(with: box).lowercased().contains("x") {
                let line = ns.lineRange(for: m.range)
                let rest = NSRange(NSMaxRange(box), NSMaxRange(line) - NSMaxRange(box))
                ts.addAttributes([.foregroundColor: NSColor.secondaryLabelColor,
                                  .strikethroughStyle: NSUnderlineStyle.single.rawValue], range: rest)
            }
        }
        each(Self.bold) { m in trait(.bold, m.range); dimEnds(m, m.range(at: 1).length) }
        each(Self.italic) { m in trait(.italic, m.range); dimEnds(m, 1) }
        each(Self.strike) { m in
            ts.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: m.range)
            dimEnds(m, 2)
        }
        each(Self.mark) { m in
            ts.addAttribute(.backgroundColor, value: Theme.markBackground, range: m.range)
            dimEnds(m, 2)
        }
        each(Self.tag) { m in ts.addAttribute(.foregroundColor, value: Theme.accent, range: m.range) }
        each(Self.autoURL) { m in
            ts.addAttributes([.foregroundColor: Theme.link,
                              .underlineStyle: NSUnderlineStyle.single.rawValue,
                              .writerLink: "url:" + ns.substring(with: m.range)], range: m.range)
        }
        each(Self.mdLink) { m in
            ts.addAttributes([.foregroundColor: syn, .writerLink: "url:" + ns.substring(with: m.range(at: 2))], range: m.range)
            ts.addAttribute(.foregroundColor, value: Theme.link, range: m.range(at: 1))
        }
        each(Self.wiki) { m in
            let inner = m.range(at: 1)
            let target = ns.substring(with: inner)
            ts.addAttributes([.foregroundColor: syn, .writerLink: "wiki:" + target], range: m.range)
            var shown = inner
            let bar = (target as NSString).range(of: "|")
            if bar.location != NSNotFound {
                shown = NSRange(inner.location + bar.location + 1, inner.length - bar.location - 1)
            }
            ts.addAttribute(.foregroundColor, value: Theme.link, range: shown)
        }
        each(Self.code) { m in
            ts.addAttributes([.font: t.mono, .backgroundColor: Theme.codeBackground,
                              .foregroundColor: NSColor.textColor], range: m.range)
            ts.removeAttribute(.writerLink, range: m.range)
            ts.removeAttribute(.strikethroughStyle, range: m.range)
            dimEnds(m, 1)
        }
        for f in fences {
            let i = NSIntersectionRange(f, r)
            if i.length > 0 { ts.setAttributes(t.codeBlock, range: i) }
        }
    }
}
