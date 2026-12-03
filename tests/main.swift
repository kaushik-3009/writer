import AppKit

// Headless editor tests. Run with scripts/test.sh.

var failures = 0
var count = 0

func check(_ name: String, _ got: String, _ want: String, file: String = #file, line: Int = #line) {
    count += 1
    if got != want {
        failures += 1
        print("✗ \(name)\n    got:  \(got.debugDescription)\n    want: \(want.debugDescription)")
    }
}

/// Runs the main run loop until `done()` holds or `timeout` passes. Use it instead of a fixed
/// wait: CI machines are slower than a laptop.
func waitUntil(_ timeout: TimeInterval = 2, _ done: () -> Bool) {
    let end = Date().addingTimeInterval(timeout)
    while !done() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
}

/// A text view wired like the app's editor. `|` in `text` marks the caret; `[` `]` wrapped in «» mark a selection.
func editor(_ text: String) -> EditorTextView {
    let tv = EditorTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
    tv.isRichText = false
    tv.allowsUndo = true
    var s = text
    var sel = NSRange(location: 0, length: 0)
    if let a = s.range(of: "«"), let b = s.range(of: "»") {
        let start = s.distance(from: s.startIndex, to: a.lowerBound)
        let end = s.distance(from: s.startIndex, to: b.lowerBound) - 1
        s = s.replacingOccurrences(of: "«", with: "").replacingOccurrences(of: "»", with: "")
        sel = NSRange(location: (String(s.prefix(start)) as NSString).length,
                      length: (String(s.prefix(end)) as NSString).length - (String(s.prefix(start)) as NSString).length)
    } else if let c = s.range(of: "|") {
        let start = s.distance(from: s.startIndex, to: c.lowerBound)
        s = s.replacingOccurrences(of: "|", with: "")
        sel = NSRange(location: (String(s.prefix(start)) as NSString).length, length: 0)
    }
    tv.string = s
    tv.setSelectedRange(sel)
    return tv
}

/// The text with the caret (or selection) marked the same way.
func show(_ tv: EditorTextView) -> String {
    let ns = tv.string as NSString
    let r = tv.selectedRange()
    if r.length == 0 { return ns.replacingCharacters(in: NSRange(location: r.location, length: 0), with: "|") }
    return ns.replacingCharacters(in: r, with: "«" + ns.substring(with: r) + "»")
}

func type(_ tv: EditorTextView, _ s: String) {
    for ch in s { tv.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)) }
}

// MARK: Indent / outdent

do {
    let tv = editor("- one\n- two|\n")
    tv.insertTab(nil)
    check("tab indents list item", show(tv), "- one\n\t- two|\n")
    tv.insertBacktab(nil)
    check("backtab outdents", show(tv), "- one\n- two|\n")
    let plain = editor("hello|")
    plain.insertTab(nil)
    check("tab in prose types a tab", show(plain), "hello\t|")
    let multi = editor("«a\nb\n»c")
    multi.insertTab(nil)
    check("tab indents selected lines", show(multi), "«\ta\n\tb»\nc")
    let spaces = editor("    - x|")
    spaces.insertBacktab(nil)
    check("backtab removes spaces", show(spaces), "- x|")
}

// MARK: Pairs and wrapping

do {
    let tv = editor("say «hi» now")
    type(tv, "*")
    check("marker wraps selection", show(tv), "say *«hi»* now")
    type(tv, "*")
    check("second marker makes bold", show(tv), "say **«hi»** now")
    let br = editor("x |")
    type(br, "(")
    check("bracket auto-closes", show(br), "x (|)")
    type(br, "a)")
    check("closer steps over", show(br), "x (a)|")
    let word = editor("|word")
    type(word, "(")
    check("no auto-close before a word", show(word), "(|word")
    let del = editor("|")
    type(del, "[")
    del.deleteBackward(nil)
    check("backspace removes empty pair", show(del), "|")
    let wiki = editor("see |")
    type(wiki, "[[")
    check("[[ makes [[]]", show(wiki), "see [[|]]")
}

// MARK: Paste URL over selection

do {
    let pb = NSPasteboard(name: .init("writer-tests-\(getpid())"))
    pb.clearContents(); pb.setString("https://example.com/a", forType: .string)
    let tv = editor("read «this» now")
    tv.pasteboard = pb
    tv.paste(nil)
    check("paste URL over selection links it", show(tv), "read [this](https://example.com/a)| now")
    pb.clearContents(); pb.setString("plain words", forType: .string)
    let p2 = editor("read «this» now")
    p2.pasteboard = pb
    p2.paste(nil)
    check("paste text replaces normally", show(p2), "read plain words| now")

    // Pasting an image saves it and embeds it.
    var saved: (Int, String, String)?
    let img = NSImage(size: NSSize(width: 4, height: 4))
    img.lockFocus(); NSColor.red.setFill(); NSRect(x: 0, y: 0, width: 4, height: 4).fill(); img.unlockFocus()
    pb.clearContents(); pb.setData(img.tiffRepresentation!, forType: .tiff)
    let p3 = editor("see |")
    p3.pasteboard = pb
    p3.saveAttachment = { data, base, ext in saved = (data.count, base, ext); return "shot.png" }
    p3.paste(nil)
    check("paste image embeds it", show(p3), "see ![[shot.png]]|")
    check("pasted image saved as png", saved?.2 ?? "none", "png")
    pb.releaseGlobally()
}

// MARK: Move lines

do {
    let tv = editor("a\nb|\nc\n")
    tv.moveLineUp(nil)
    check("move line up", show(tv), "b|\na\nc\n")
    tv.moveLineDown(nil)
    tv.moveLineDown(nil)
    check("move line down twice", show(tv), "a\nc\nb|\n")
    let last = editor("a\nb|")
    last.moveLineUp(nil)
    check("move last line up", show(last), "b|\na")
    let toLast = editor("a|\nb")
    toLast.moveLineDown(nil)
    check("move line down to the end", show(toLast), "b\na|")
}

// MARK: Lists

do {
    let tv = editor("- [ ] task|")
    tv.insertNewline(nil)
    check("task continues", show(tv), "- [ ] task\n- [ ] |")
    tv.insertNewline(nil)
    check("empty task ends list", show(tv), "- [ ] task\n|")
    let n = editor("9. nine|")
    n.insertNewline(nil)
    check("numbers increment", show(n), "9. nine\n10. |")
}

testSwitcher()
testHTML()
testFigures()
testRichText()
testDaily()
testHighlighterBits()
testBacklinks()
testMove()
testAttachments()
testCapture()
testTabs()
testProperties()
testTemplates()
testFolding()
testWebPage()
testUpdater()
testVim()
testQuickNew()
testWordCount()
testMigration()

print(failures == 0 ? "✓ \(count) checks passed" : "\(failures) of \(count) checks failed")
exit(failures == 0 ? 0 : 1)
