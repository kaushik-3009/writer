import AppKit

func testFolding() {
    _ = NSApplication.shared
    let raw = FileManager.default.temporaryDirectory.appendingPathComponent("writer-fold-\(getpid())")
    try? FileManager.default.createDirectory(at: raw, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: raw) }
    let text = "# One\nalpha\n\n## Sub\nbeta\n```\n# not a heading\n```\n# Two\ngamma\n"
    try? text.write(to: raw.appendingPathComponent("F.md"), atomically: true, encoding: .utf8)
    let v = Vault(root: raw)
    defer { UserDefaults.standard.removeObject(forKey: "tabs:" + v.root.path) }
    let wc = MainWindowController(vault: v)
    _ = wc.window
    wc.open(v.root.appendingPathComponent("F.md"))
    let tv = wc.editor.textView!
    let ns = { tv.string as NSString }
    let f = tv.folds
    func hiddenText() -> String { f.hidden.map { ns().substring(with: $0).debugDescription }.joined(separator: " ") }
    func height() -> CGFloat {
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))   // let deferred re-layout happen
        tv.layoutManager!.ensureLayout(for: tv.textContainer!)
        return tv.layoutManager!.usedRect(for: tv.textContainer!).height
    }
    let full = height()

    check("section ends at the next heading of the same level, skipping fences",
          f.section(0, in: ns()).map { ns().substring(with: $0) } ?? "nil",
          "\nalpha\n\n## Sub\nbeta\n```\n# not a heading\n```")
    check("a sub-section stops at a higher heading",
          f.section(13, in: ns()).map { ns().substring(with: $0) } ?? "nil", "\nbeta\n```\n# not a heading\n```")
    check("headings in fences aren't foldable", f.level(at: 28, in: ns()).map(String.init) ?? "nil", "nil")

    tv.setSelectedRange(NSRange(location: 2, length: 0))
    tv.foldSection(nil)
    check("fold hides the section", "\(f.headings)", "[0]")
    check("folding shortens the note", height() < full - 60 ? "shorter" : "\(height()) vs \(full)", "shorter")
    let g = tv.layoutManager!.glyphIndexForCharacter(at: 8)
    check("hidden text is laid out at zero width", tv.layoutManager!.propertyForGlyph(at: g) == .controlCharacter ? "ok" : "visible", "ok")
    check("the next heading stays on its own line",
          tv.layoutManager!.lineFragmentRect(forGlyphAt: tv.layoutManager!.glyphIndexForCharacter(at: 52), effectiveRange: nil).minY
            > tv.layoutManager!.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil).minY ? "ok" : "joined", "ok")

    // Typing above the fold moves it along.
    tv.setSelectedRange(NSRange(location: 0, length: 0))
    tv.insertText("Intro\n", replacementRange: tv.selectedRange())
    check("fold follows its heading", "\(f.headings)", "[6]")
    check("still hides the same text", hiddenText(), "\"\\nalpha\\n\\n## Sub\\nbeta\\n```\\n# not a heading\\n```\"")

    // Typing at the end of the folded heading keeps it folded.
    tv.setSelectedRange(NSRange(location: 11, length: 0))
    tv.insertText("!", replacementRange: tv.selectedRange())
    check("editing the heading keeps the fold", "\(f.headings) \(ns().substring(with: NSRange(location: 6, length: 7)))", "[6] # One!\n")

    // A jump into hidden text unfolds it.
    tv.setSelectedRange(NSRange(location: 16, length: 0))
    check("revealing hidden text unfolds", "\(f.headings)", "[]")

    let open = height()
    tv.foldAll(nil)
    check("fold all", "\(f.headings)", "[6, 20, 56]")
    check("nested folds merge", "\(f.hidden.count)", "2")
    tv.unfoldAll(nil)
    check("unfold all", "\(f.headings) \(f.hidden.count)", "[] 0")
    check("unfolded height is back", abs(height() - open) < 1 ? "ok" : "\(height()) vs \(open)", "ok")

    // Clicking the gutter chevron unfolds; a click elsewhere in the gutter falls through to the text.
    tv.foldAll(nil)
    _ = height()
    if let r = tv.chevronRect(for: 6) {
        let mid = NSPoint(x: r.midX, y: r.midY)
        check("gutter takes clicks on a chevron", tv.foldGutter.hitTest(mid) === tv.foldGutter ? "ok" : "missed", "ok")
        check("but not beside one", tv.foldGutter.hitTest(NSPoint(x: r.midX, y: r.midY + 300)) == nil ? "ok" : "took it", "ok")
        let w = tv.convert(mid, to: nil)
        let e = NSEvent.mouseEvent(with: .leftMouseDown, location: w, modifierFlags: [], timestamp: 0,
                                   windowNumber: tv.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        tv.foldGutter.mouseDown(with: e)
        check("clicking the chevron unfolds", "\(f.isFolded(6))", "false")
    } else {
        check("chevron rect", "nil", "rect")
    }
    tv.unfoldAll(nil)

    // Deleting into a fold opens it.
    tv.setSelectedRange(NSRange(location: 20, length: 0))
    tv.foldSection(nil)   // folds "## Sub"
    check("fold the sub-section", "\(f.headings)", "[20]")
    tv.setSelectedRange(NSRange(location: 6, length: 20))
    tv.insertText("", replacementRange: tv.selectedRange())
    check("an edit reaching into a fold unfolds it", "\(f.headings)", "[]")
    wc.window?.close()
}
