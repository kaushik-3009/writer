import AppKit

// Command palette and heading outline, driven through a real window controller on a temp vault.
func testSwitcher() {
    _ = NSApplication.shared
    NSApp.mainMenu = MainMenu.build()
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("writer-tests-\(getpid())")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let note = dir.appendingPathComponent("Note.md")
    try? "# Top\ntext\n## Second\n```\n# not a heading\n```\n### Third\n".write(to: note, atomically: true, encoding: .utf8)
    let wc = MainWindowController(vault: Vault(root: dir))
    _ = wc.window
    wc.open(note)

    wc.switcher.show(.headings)
    check("outline lists headings, skipping code", wc.switcher.listedTitles.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: ","),
          "Top,Second,Third")
    wc.switcher.show(.headings, query: "thi")
    check("outline filters", wc.switcher.listedTitles.joined(separator: ","), "Third")
    wc.switcher.choose(0)
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    let sel = wc.editor.textView.selectedRange()
    check("choosing a heading selects it", (wc.editor.storage.string as NSString).substring(with: sel), "### Third")

    wc.switcher.show(.commands, query: "focus mode")
    check("palette finds menu commands", wc.switcher.listedTitles.first ?? "", "Focus Mode")
    let before = wc.editor.textView.focusMode
    wc.switcher.choose(0)
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    check("palette runs the command", String(wc.editor.textView.focusMode != before), "true")
    wc.toggleFocusMode(nil)   // put the user's setting back

    // A plain click on a rendered wiki link follows it; on the caret's own line it just places the caret.
    let other = dir.appendingPathComponent("Other.md")
    try? "# Other\n".write(to: other, atomically: true, encoding: .utf8)
    wc.vault.rescan()
    let linking = dir.appendingPathComponent("Linking.md")
    try? "first line\n\nsee [[Other]] here\n".write(to: linking, atomically: true, encoding: .utf8)
    wc.vault.rescan()
    wc.open(linking)
    let tv = wc.editor.textView!
    tv.setSelectedRange(NSRange(location: 2, length: 0))   // caret on the first line
    wc.editor.highlighter.highlightAll(wc.editor.storage)
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    func click(at charIndex: Int) {
        let lm = tv.layoutManager!, tc = tv.textContainer!
        lm.ensureLayout(for: tc)
        let g = lm.glyphIndexForCharacter(at: charIndex)
        let r = lm.boundingRect(forGlyphRange: NSRange(location: g, length: 1), in: tc)
        let p = NSPoint(x: r.midX + tv.textContainerOrigin.x, y: r.midY + tv.textContainerOrigin.y)
        let inWindow = tv.convert(p, to: nil)
        let e = NSEvent.mouseEvent(with: .leftMouseDown, location: inWindow, modifierFlags: [], timestamp: 0,
                                   windowNumber: wc.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        tv.mouseDown(with: e)
    }
    let linkAt = ((tv.string as NSString).range(of: "Other")).location + 1
    click(at: linkAt)
    check("plain click on a rendered link follows it", wc.editor.url?.lastPathComponent ?? "nil", "Other.md")
    wc.open(linking)
    tv.setSelectedRange(NSRange(location: linkAt, length: 0))   // caret on the link's line: link shows raw
    wc.editor.highlighter.highlightAll(wc.editor.storage)
    let mouseUp = NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0,
                                     windowNumber: wc.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
    NSApp.postEvent(mouseUp, atStart: false)   // ends NSTextView's mouse tracking loop
    click(at: linkAt)
    check("click on the caret line stays put", wc.editor.url?.lastPathComponent ?? "nil", "Linking.md")
    wc.window?.close()
}
