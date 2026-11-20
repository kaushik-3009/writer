import AppKit

/// Optional Vim keys for the editor (Settings ▸ Vim keys). Normal, insert and visual modes with
/// counts, the everyday motions, d/c/y operators, iw/aw text objects, registers for p/P,
/// u / ⌃R for undo and redo, and / n N through the find bar. ⌘ shortcuts keep working in every mode.
final class Vim {
    enum Mode: Equatable { case normal, insert, visual, visualLine }

    var mode: Mode = .normal { didSet { if mode != oldValue { onModeChange?(mode) } } }
    var onModeChange: ((Mode) -> Void)?
    /// Keys typed so far for a command that isn't finished ("2d", "g", "ci").
    var pending = ""
    /// The unnamed register: what d, c and y took. Writer keeps it to itself; the clipboard is untouched.
    var register = ""
    var registerIsLines = false
    /// Where visual mode started, and the end that moves.
    var anchor = 0
    var head = 0

    var label: String {
        switch mode {
        case .normal: return "NORMAL"
        case .insert: return "INSERT"
        case .visual: return "VISUAL"
        case .visualLine: return "VISUAL LINE"
        }
    }

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "vimMode") }
        set { UserDefaults.standard.set(newValue, forKey: "vimMode"); Settings.changed() }
    }

    // MARK: Text helpers (character indexes in an NSString)

    enum Kind { case space, word, punct }
    static func kind(_ c: unichar) -> Kind {
        if c == 32 || c == 9 || c == 10 || c == 13 { return .space }
        if let s = Unicode.Scalar(c), CharacterSet.alphanumerics.contains(s) || c == 95 { return .word }
        return .punct
    }

    static func lineStart(_ ns: NSString, _ i: Int) -> Int { ns.lineRange(for: NSRange(location: min(i, ns.length), length: 0)).location }
    /// Index of the line's last character before its line break (or the line start for an empty line).
    static func lineLast(_ ns: NSString, _ i: Int) -> Int {
        let r = ns.lineRange(for: NSRange(location: min(i, ns.length), length: 0))
        var end = NSMaxRange(r)
        if end > r.location, ns.character(at: end - 1) == 10 { end -= 1 }
        return max(r.location, end - 1)
    }
    static func lineEnd(_ ns: NSString, _ i: Int) -> Int {   // before the line break
        let r = ns.lineRange(for: NSRange(location: min(i, ns.length), length: 0))
        var end = NSMaxRange(r)
        if end > r.location, ns.character(at: end - 1) == 10 { end -= 1 }
        return end
    }
    static func firstNonBlank(_ ns: NSString, _ i: Int) -> Int {
        var p = lineStart(ns, i)
        let end = lineEnd(ns, i)
        while p < end, ns.character(at: p) == 32 || ns.character(at: p) == 9 { p += 1 }
        return p
    }
    /// Where a normal-mode caret may sit on its line (not on the line break unless the line is empty).
    static func clamp(_ ns: NSString, _ i: Int) -> Int {
        guard ns.length > 0 else { return 0 }
        let i = min(max(0, i), ns.length)
        return min(i, lineLast(ns, i == ns.length ? max(0, i - 1) : i))
    }

    static func wordForward(_ ns: NSString, _ i: Int) -> Int {
        let n = ns.length
        guard i < n else { return n }
        var p = i
        let k = kind(ns.character(at: p))
        if k != .space { while p < n, kind(ns.character(at: p)) == k { p += 1 } }
        while p < n, kind(ns.character(at: p)) == .space {
            // An empty line is a word of its own.
            if ns.character(at: p) == 10, p + 1 < n, ns.character(at: p + 1) == 10, p + 1 > i { return p + 1 }
            p += 1
        }
        return p
    }
    static func wordBackward(_ ns: NSString, _ i: Int) -> Int {
        var p = i
        while p > 0, kind(ns.character(at: p - 1)) == .space { p -= 1 }
        guard p > 0 else { return 0 }
        let k = kind(ns.character(at: p - 1))
        while p > 0, kind(ns.character(at: p - 1)) == k { p -= 1 }
        return p
    }
    static func wordEnd(_ ns: NSString, _ i: Int) -> Int {
        let n = ns.length
        var p = i + 1
        while p < n, kind(ns.character(at: p)) == .space { p += 1 }
        guard p < n else { return max(0, n - 1) }
        let k = kind(ns.character(at: p))
        while p + 1 < n, kind(ns.character(at: p + 1)) == k { p += 1 }
        return p
    }
    /// The word (or run of punctuation or spaces) under `i`; with `around`, plus the spaces after it.
    static func wordObject(_ ns: NSString, _ i: Int, around: Bool) -> NSRange {
        guard ns.length > 0 else { return NSRange(location: 0, length: 0) }
        let i = min(i, ns.length - 1)
        let k = kind(ns.character(at: i))
        var a = i, b = i + 1
        while a > 0, kind(ns.character(at: a - 1)) == k, ns.character(at: a - 1) != 10 { a -= 1 }
        while b < ns.length, kind(ns.character(at: b)) == k, ns.character(at: b) != 10 { b += 1 }
        if around {
            var c = b
            while c < ns.length, ns.character(at: c) == 32 || ns.character(at: c) == 9 { c += 1 }
            if c > b { b = c } else { while a > 0, ns.character(at: a - 1) == 32 || ns.character(at: a - 1) == 9 { a -= 1 } }
        }
        return NSRange(location: a, length: b - a)
    }
    /// The same column `count` lines down (negative: up).
    static func lineMove(_ ns: NSString, _ i: Int, _ count: Int) -> Int {
        let start = lineStart(ns, i)
        let col = i - start
        var s = start
        if count > 0 {
            for _ in 0..<count {
                let next = NSMaxRange(ns.lineRange(for: NSRange(location: s, length: 0)))
                guard next < ns.length else { break }
                s = next
            }
        } else {
            for _ in 0..<(-count) {
                guard s > 0 else { break }
                s = lineStart(ns, s - 1)
            }
        }
        return min(s + col, lineLast(ns, s))
    }
    static func paragraph(_ ns: NSString, _ i: Int, forward: Bool) -> Int {
        var p = lineStart(ns, i)
        func blank(_ s: Int) -> Bool { lineEnd(ns, s) == s }
        if forward {
            while p < ns.length, blank(p) { p = NSMaxRange(ns.lineRange(for: NSRange(location: p, length: 0))) }
            while p < ns.length, !blank(p) { p = NSMaxRange(ns.lineRange(for: NSRange(location: p, length: 0))) }
            return min(p, ns.length)
        } else {
            while p > 0, blank(lineStart(ns, p - 1)) { p = lineStart(ns, p - 1) }
            while p > 0, !blank(lineStart(ns, p - 1)) { p = lineStart(ns, p - 1) }
            return p > 0 ? lineStart(ns, p - 1) : 0
        }
    }
    /// The full lines covering `a`…`b`, including the last line break.
    static func lines(_ ns: NSString, _ a: Int, _ b: Int) -> NSRange {
        let s = lineStart(ns, min(a, b))
        let e = NSMaxRange(ns.lineRange(for: NSRange(location: min(max(a, b), max(0, ns.length - 1)), length: 0)))
        return NSRange(location: s, length: max(0, e - s))
    }
}

extension EditorTextView {
    private var vns: NSString { string as NSString }
    private var caret: Int { selectedRange().location }

    private func put(_ i: Int) { setSelectedRange(NSRange(location: i, length: 0)); scrollRangeToVisible(selectedRange()) }

    func vimEnter(_ mode: Vim.Mode) {
        vim.pending = ""
        let old = vim.mode
        vim.mode = mode
        if mode == .normal {
            // Leaving insert steps back one character, like Vim.
            var i = caret
            if old == .insert, i > Vim.lineStart(vns, i) { i -= 1 }
            if old == .visual || old == .visualLine { i = vim.head }
            put(Vim.clamp(vns, i))
        }
        updateInsertionPointStateAndRestartTimer(true)
        needsDisplay = true
    }

    /// Handles a key in normal or visual mode. Returns false to let the text view have it.
    func vimKey(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .control, .option])
        if mods.contains(.command) { return false }   // menus and ⌘ shortcuts as usual
        guard let chars = event.charactersIgnoringModifiers, !chars.isEmpty else { return false }
        if vim.mode == .insert {
            if event.keyCode == 53 || (mods == .control && chars == "[") { vimEnter(.normal); return true }
            return false
        }
        if event.keyCode == 53 { vimEnter(.normal); return true }   // Esc
        if mods == .control {
            if chars == "r" { undoManager?.redo(); put(Vim.clamp(vns, caret)); return true }
            if chars == "d" { vimRun("\(visibleLines / 2)j"); return true }
            if chars == "u" { vimRun("\(visibleLines / 2)k"); return true }
            return true
        }
        switch event.keyCode {
        case 123: vimRun(vim.pending + "h"); return true   // arrows behave like hjkl
        case 124: vimRun(vim.pending + "l"); return true
        case 125: vimRun(vim.pending + "j"); return true
        case 126: vimRun(vim.pending + "k"); return true
        case 51: vimRun(vim.pending + "h"); return true    // delete key moves left, as in Vim
        case 36: vimRun(vim.pending + "j"); put(Vim.firstNonBlank(vns, caret)); return true
        default: break
        }
        guard let ch = event.characters, !ch.isEmpty else { return true }
        vimRun(vim.pending + ch)
        return true
    }

    private var visibleLines: Int {
        let h = enclosingScrollView?.contentSize.height ?? 400
        let line = (font?.pointSize ?? 15) * 1.6
        return max(2, Int(h / line))
    }

    /// Runs (or keeps collecting) a command. Public so tests can drive it.
    func vimRun(_ keys: String) {
        vim.pending = ""
        var s = Substring(keys)
        // A count, unless the command is just "0" (line start).
        var count = 1, hadCount = false
        if let f = s.first, f.isNumber, f != "0" {
            var n = ""
            while let c = s.first, c.isNumber { n.append(c); s.removeFirst() }
            count = Int(n) ?? 1
            hadCount = true
        }
        guard let c = s.first else { vim.pending = keys; return }
        let rest = s.dropFirst()
        let ns = vns
        let visual = vim.mode == .visual || vim.mode == .visualLine

        // Motions shared by normal and visual mode and by operators.
        func motion(_ m: Substring, from i: Int) -> (target: Int, inclusive: Bool, linewise: Bool)?? {
            guard let k = m.first else { return .some(nil) }   // incomplete
            switch k {
            case "h": return (max(Vim.lineStart(ns, i), i - count), false, false)
            case "l": return (min(Vim.lineEnd(ns, i), i + count), false, false)
            case "j": return (Vim.lineMove(ns, i, count), false, true)
            case "k": return (Vim.lineMove(ns, i, -count), false, true)
            case "w", "W":
                var p = i
                for _ in 0..<count { p = Vim.wordForward(ns, p) }
                return (p, false, false)
            case "b", "B":
                var p = i
                for _ in 0..<count { p = Vim.wordBackward(ns, p) }
                return (p, false, false)
            case "e", "E":
                var p = i
                for _ in 0..<count { p = Vim.wordEnd(ns, p) }
                return (p, true, false)
            case "0": return (Vim.lineStart(ns, i), false, false)
            case "^": return (Vim.firstNonBlank(ns, i), false, false)
            case "$": return (Vim.lineLast(ns, Vim.lineMove(ns, i, count - 1)), true, false)
            case "}":
                var p = i
                for _ in 0..<count { p = Vim.paragraph(ns, p, forward: true) }
                return (p, false, false)
            case "{":
                var p = i
                for _ in 0..<count { p = Vim.paragraph(ns, p, forward: false) }
                return (p, false, false)
            case "G":
                let t = hadCount ? Vim.lineMove(ns, 0, count - 1) : Vim.lineStart(ns, max(0, ns.length - (ns.hasSuffix("\n") ? 1 : 0)))
                return (Vim.firstNonBlank(ns, t), false, true)
            case "g":
                guard let k2 = m.dropFirst().first else { return .some(nil) }
                if k2 == "g" { return (Vim.firstNonBlank(ns, Vim.lineMove(ns, 0, count - 1)), false, true) }
                if k2 == "e" { return (Vim.wordBackward(ns, i), true, false) }
                return nil
            default: return nil
            }
        }

        if visual {
            switch c {
            case "d", "x", "y", "c", ">", "<", "~":
                var r = selectedRange()
                if vim.mode == .visualLine { r = Vim.lines(ns, r.location, max(r.location, NSMaxRange(r) - 1)) }
                let lines = vim.mode == .visualLine
                if c == "y" {
                    yank(r, lines: lines)
                    vimEnter(.normal); put(Vim.clamp(vns, r.location))
                } else if c == ">" || c == "<" {
                    shiftLines(r, right: c == ">")
                    vimEnter(.normal)
                } else if c == "~" {
                    let t = ns.substring(with: r)
                    edit(r, t.map { $0.isUppercase ? $0.lowercased() : $0.uppercased() }.joined())
                    vimEnter(.normal); put(Vim.clamp(vns, r.location))
                } else {
                    yank(r, lines: lines)
                    edit(r, c == "c" && lines ? "\n" : "")
                    if c == "c" { vim.mode = .insert; put(r.location) } else { vimEnter(.normal); put(Vim.clamp(vns, r.location)) }
                }
            case "o":
                let old = vim.anchor
                vim.anchor = vim.head
                extendVisual(to: old)
            case "v": if vim.mode == .visual { vimEnter(.normal) } else { vim.mode = .visual; extendVisual(to: visualHead) }
            case "V": if vim.mode == .visualLine { vimEnter(.normal) } else { vim.mode = .visualLine; extendVisual(to: visualHead) }
            default:
                switch motion(s, from: visualHead) {
                case .some(.some(let m)): extendVisual(to: Vim.clamp(ns, m.target))
                case .some(.none): vim.pending = keys
                case .none: break
                }
            }
            return
        }

        switch c {
        // Entering insert mode.
        case "i": vim.mode = .insert
        case "a": vim.mode = .insert; put(caret < Vim.lineEnd(ns, caret) ? caret + 1 : caret)
        case "I": vim.mode = .insert; put(Vim.firstNonBlank(ns, caret))
        case "A": vim.mode = .insert; put(Vim.lineEnd(ns, caret))
        case "o", "O":
            let at = c == "o" ? Vim.lineEnd(ns, caret) : Vim.lineStart(ns, caret)
            let indent = ns.substring(with: NSRange(location: Vim.lineStart(ns, caret), length: Vim.firstNonBlank(ns, caret) - Vim.lineStart(ns, caret)))
            edit(NSRange(location: at, length: 0), c == "o" ? "\n" + indent : indent + "\n")
            put(c == "o" ? at + 1 + (indent as NSString).length : at + (indent as NSString).length)
            vim.mode = .insert
        case "v": vim.anchor = caret; vim.mode = .visual; extendVisual(to: caret)
        case "V": vim.anchor = caret; vim.mode = .visualLine; extendVisual(to: caret)

        // Simple edits.
        case "x", "X":
            let line = NSRange(location: Vim.lineStart(ns, caret), length: Vim.lineEnd(ns, caret) - Vim.lineStart(ns, caret))
            let r = c == "x"
                ? NSIntersectionRange(NSRange(location: caret, length: count), line)
                : NSRange(location: max(line.location, caret - count), length: caret - max(line.location, caret - count))
            guard r.length > 0 else { return }
            yank(r, lines: false)
            edit(r, "")
            put(Vim.clamp(vns, r.location))
        case "D": vimRun("d$")
        case "C": vimRun("c$")
        case "Y": vimRun("\(count)yy")
        case "s": vimRun("\(count)cl")
        case "S": vimRun("\(count)cc")
        case "r":
            guard let ch = rest.first else { vim.pending = keys; return }
            let r = NSRange(location: caret, length: 1)
            guard caret < Vim.lineEnd(ns, caret) else { return }
            edit(r, String(ch))
            put(r.location)
        case "~":
            let end = min(Vim.lineEnd(ns, caret), caret + count)
            let r = NSRange(location: caret, length: end - caret)
            guard r.length > 0 else { return }
            edit(r, ns.substring(with: r).map { $0.isUppercase ? $0.lowercased() : $0.uppercased() }.joined())
            put(Vim.clamp(vns, end))
        case "J":
            for _ in 0..<max(1, count) {
                let end = Vim.lineEnd(vns, caret)
                guard end < vns.length else { break }
                var next = end + 1
                while next < vns.length, vns.character(at: next) == 32 || vns.character(at: next) == 9 { next += 1 }
                edit(NSRange(location: end, length: next - end), next < vns.length && vns.character(at: next) != 10 ? " " : "")
                put(end)
            }
        case "p", "P":
            guard !vim.register.isEmpty else { return }
            let text = String(repeating: vim.register, count: count)
            if vim.registerIsLines {
                let at = c == "p" ? NSMaxRange(ns.lineRange(for: NSRange(location: caret, length: 0))) : Vim.lineStart(ns, caret)
                let needsBreak = c == "p" && at == ns.length && !ns.hasSuffix("\n") && ns.length > 0
                edit(NSRange(location: at, length: 0), needsBreak ? "\n" + String(text.dropLast()) : text)
                put(Vim.firstNonBlank(vns, at + (needsBreak ? 1 : 0)))
            } else {
                let at = c == "p" && caret < Vim.lineEnd(ns, caret) ? caret + 1 : caret
                edit(NSRange(location: at, length: 0), text)
                put(at + (text as NSString).length - 1)
            }
        case "u":
            for _ in 0..<count { undoManager?.undo() }
            put(Vim.clamp(vns, caret))
        case "/": performFindPanelAction(NSFindPanelAction.showFindPanel.rawValue)
        case "n", "N":
            let item = NSMenuItem()
            item.tag = c == "n" ? NSTextFinder.Action.nextMatch.rawValue : NSTextFinder.Action.previousMatch.rawValue
            performTextFinderAction(item)
        case ">", "<":
            guard let k = rest.first else { vim.pending = keys; return }
            guard k == c else { return }
            shiftLines(Vim.lines(ns, caret, Vim.lineMove(ns, caret, count - 1)), right: c == ">")
            put(Vim.firstNonBlank(vns, caret))

        // Operators: d, c, y followed by a motion, a text object, or themselves (whole lines).
        case "d", "c", "y":
            guard let k = rest.first else { vim.pending = keys; return }
            var r: NSRange
            var lines = false
            var mrest = rest
            var mcount = 1
            if let f = mrest.first, f.isNumber, f != "0" {
                var n = ""
                while let x = mrest.first, x.isNumber { n.append(x); mrest.removeFirst() }
                mcount = Int(n) ?? 1
            }
            let total = count * mcount
            if mrest.first == c {   // dd, cc, yy
                r = Vim.lines(ns, caret, Vim.lineMove(ns, caret, total - 1))
                lines = true
            } else if mrest.first == "i" || mrest.first == "a" {
                guard let obj = mrest.dropFirst().first else { vim.pending = keys; return }
                guard obj == "w" || obj == "W" else { return }
                r = Vim.wordObject(ns, caret, around: mrest.first == "a")
            } else {
                // cw acts like ce, as in Vim.
                var m = mrest
                if c == "c", m.first == "w" || m.first == "W", caret < ns.length, Vim.kind(ns.character(at: caret)) != .space {
                    m = Substring("e" + m.dropFirst())
                }
                let saved = count
                count = total
                let found = motion(m, from: caret)
                count = saved
                switch found {
                case .some(.some(let mo)):
                    if mo.linewise && (m.first == "j" || m.first == "k" || m.first == "G" || m.first == "g") {
                        r = Vim.lines(ns, caret, mo.target)
                        lines = true
                    } else {
                        let a = min(caret, mo.target), b = max(caret, mo.target) + (mo.inclusive ? 1 : 0)
                        r = NSRange(location: a, length: min(b, ns.length) - a)
                    }
                case .some(.none): vim.pending = keys; return
                case .none: return
                }
            }
            _ = k
            guard r.length > 0 || c == "c" else { return }
            yank(r, lines: lines)
            if c == "y" {
                put(Vim.clamp(vns, lines ? caret : min(caret, r.location)))
            } else if c == "d" {
                // Deleting the last lines also takes the line break before them.
                if lines, NSMaxRange(r) == ns.length, r.location > 0, !ns.substring(with: r).hasSuffix("\n") {
                    r = NSRange(location: r.location - 1, length: r.length + 1)
                }
                edit(r, "")
                put(lines ? Vim.firstNonBlank(vns, min(r.location, max(0, vns.length - 1))) : Vim.clamp(vns, r.location))
            } else {
                // c on whole lines keeps an empty line to type into.
                edit(r, lines ? "\n" : "")
                put(r.location)
                vim.mode = .insert
            }

        default:
            switch motion(s, from: caret) {
            case .some(.some(let m)): put(Vim.clamp(ns, m.target))
            case .some(.none): vim.pending = keys
            case .none: break
            }
        }
    }

    private var visualHead: Int { vim.head }

    /// Visual selection from the anchor to `head`, both inclusive; whole lines in line mode.
    func extendVisual(to head: Int) {
        let ns = vns
        vim.head = head
        var r: NSRange
        if vim.mode == .visualLine {
            r = Vim.lines(ns, vim.anchor, head)
        } else {
            let a = min(vim.anchor, head), b = min(ns.length, max(vim.anchor, head) + 1)
            r = NSRange(location: a, length: b - a)
        }
        setSelectedRange(r, affinity: head < vim.anchor ? .upstream : .downstream, stillSelecting: false)
        scrollRangeToVisible(NSRange(location: head, length: 0))
    }

    private func yank(_ r: NSRange, lines: Bool) {
        var t = vns.substring(with: r)
        if lines, !t.hasSuffix("\n") { t += "\n" }
        vim.register = t
        vim.registerIsLines = lines
    }

    /// One undoable replacement.
    private func edit(_ r: NSRange, _ text: String) {
        guard shouldChangeText(in: r, replacementString: text) else { return }
        textStorage?.replaceCharacters(in: r, with: text)
        didChangeText()
    }

    private func shiftLines(_ r: NSRange, right: Bool) {
        let block = vns.substring(with: r)
        let lines = block.components(separatedBy: "\n")
        let out = lines.enumerated().map { i, l -> String in
            if i == lines.count - 1, l.isEmpty { return l }
            if right { return l.isEmpty ? l : "\t" + l }
            if l.hasPrefix("\t") { return String(l.dropFirst()) }
            var n = 0
            for ch in l.prefix(4) { if ch == " " { n += 1 } else { break } }
            return String(l.dropFirst(n))
        }.joined(separator: "\n")
        edit(r, out)
    }
}

// MARK: Wiring into the text view

extension EditorTextView {
    /// The block caret shown in normal mode: the character under the cursor, or a space's width at a line end.
    var vimBlockRect: NSRect? {
        guard vimOn, vim.mode == .normal, selectedRange().length == 0, let lm = layoutManager, let tc = textContainer else { return nil }
        let ns = string as NSString
        let i = selectedRange().location
        let spaceWidth = ((font ?? .systemFont(ofSize: 15)).maximumAdvancement.width * 0.5).rounded()
        if ns.length == 0 || i >= ns.length || ns.character(at: i) == 10 {
            // An empty spot: a narrow block where the caret would be.
            var r: NSRect
            if i >= ns.length, lm.extraLineFragmentTextContainer != nil {
                r = lm.extraLineFragmentUsedRect
            } else if ns.length > 0 {
                let g = lm.glyphIndexForCharacter(at: min(i, ns.length - 1))
                let line = lm.lineFragmentUsedRect(forGlyphAt: g, effectiveRange: nil)
                let x = i < ns.length ? lm.location(forGlyphAt: g).x + line.minX : line.maxX
                r = NSRect(x: i < ns.length ? x : line.maxX, y: line.minY, width: 0, height: line.height)
                if i >= ns.length {
                    let last = lm.boundingRect(forGlyphRange: NSRange(location: g, length: 1), in: tc)
                    r.origin.x = last.maxX
                }
            } else {
                r = NSRect(x: 0, y: 0, width: 0, height: (font?.pointSize ?? 15) * 1.4)
            }
            r.size.width = spaceWidth
            return r.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
        }
        let g = lm.glyphRange(forCharacterRange: NSRange(location: i, length: 1), actualCharacterRange: nil)
        var r = lm.boundingRect(forGlyphRange: g, in: tc)
        if r.width < 2 { r.size.width = spaceWidth }
        return r.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }

    func drawVimBlock(in dirtyRect: NSRect) {
        guard let r = vimBlockRect, r.intersects(dirtyRect), window?.firstResponder === self else { return }
        Palette.accent.withAlphaComponent(0.38).setFill()
        NSBezierPath(roundedRect: r, xRadius: 2, yRadius: 2).fill()
    }

    /// The system caret hides in normal and visual mode; the block stands in for it.
    func syncVimCaret() {
        insertionPointColor = vimOn && vim.mode != .insert ? .clear : Palette.accent
        if let r = lastVimBlock { setNeedsDisplay(r.insetBy(dx: -2, dy: -2)) }
        lastVimBlock = vimBlockRect
        if let r = lastVimBlock { setNeedsDisplay(r.insetBy(dx: -2, dy: -2)) }
    }
}
