import AppKit

func testVim() {
    _ = NSApplication.shared
    let raw = FileManager.default.temporaryDirectory.appendingPathComponent("writer-vim-\(getpid())")
    try? FileManager.default.createDirectory(at: raw, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: raw) }
    try? "x\n".write(to: raw.appendingPathComponent("V.md"), atomically: true, encoding: .utf8)
    let v = Vault(root: raw)
    defer { UserDefaults.standard.removeObject(forKey: "tabs:" + v.root.path) }
    let wc = MainWindowController(vault: v)
    _ = wc.window
    wc.open(v.root.appendingPathComponent("V.md"))
    let tv = wc.editor.textView!
    tv.vimOn = true
    let pb = NSPasteboard.general.changeCount

    func reset(_ text: String, _ at: Int) {
        tv.string = text
        tv.vim.mode = .normal
        tv.vim.pending = ""
        tv.setSelectedRange(NSRange(location: at, length: 0))
    }
    func run(_ keys: [String]) { for k in keys { tv.vimRun(tv.vim.pending + k) } }
    func state() -> String {
        let s = tv.string as NSString, i = tv.selectedRange().location
        return s.replacingCharacters(in: NSRange(location: i, length: 0), with: "|")
    }

    reset("one two three\nfour", 0)
    run(["w"]); check("w moves to the next word", state(), "one |two three\nfour")
    run(["e"]); check("e moves to the word end", state(), "one tw|o three\nfour")
    run(["b"]); check("b moves back", state(), "one |two three\nfour")
    run(["$"]); check("$ sits on the last character", state(), "one two thre|e\nfour")
    run(["j"]); check("j keeps the column within the line", state(), "one two three\nfou|r")
    run(["0"]); check("0 goes to the line start", state(), "one two three\n|four")
    run(["g", "g"]); check("gg goes to the top", state(), "|one two three\nfour")
    run(["G"]); check("G goes to the last line", state(), "one two three\n|four")
    run(["2", "k"]); check("a count past the top stops at the first line", state(), "|one two three\nfour")

    reset("one two three", 0)
    run(["d", "w"]); check("dw deletes a word", state(), "|two three")
    run(["c", "w"]); check("cw changes to the word end", state(), "| three")
    check("c enters insert mode", tv.vim.label, "INSERT")
    tv.vimEnter(.normal)

    reset("a\nb\nc\n", 2)
    run(["d", "d"]); check("dd deletes the line", state(), "a\n|c\n")
    run(["p"]); check("p puts lines below", state(), "a\nc\n|b\n")
    reset("a\nb\nc", 4)
    run(["d", "d"]); check("dd on the last line takes the break before it", state(), "a\n|b")

    reset("hello world", 6)
    run(["d", "i", "w"]); check("diw deletes the word under the caret", state(), "hello| ")
    reset("hello world", 0)
    run(["d", "a", "w"]); check("daw takes the space too", state(), "|world")
    reset("hello world", 0)
    run(["2", "x"]); check("2x deletes two characters", state(), "|llo world")
    run(["P"]); check("P puts characters before", state(), "h|ello world")
    run(["r", "J"]); check("r replaces one character", state(), "h|Jllo world")
    run(["y", "y"]); check("yy keeps the caret", state(), "h|Jllo world")
    check("yanking leaves the clipboard alone", "\(NSPasteboard.general.changeCount == pb)", "true")

    reset("one\n  two", 0)
    run(["J"]); check("J joins lines with a space", state(), "one| two")
    reset("ab", 0)
    run(["A"]); check("A appends at the line end", state(), "ab|")
    reset("  ab", 3)
    run(["I"]); check("I inserts at the first non-blank", state(), "  |ab")
    reset("  ab\ncd", 3)
    run(["o"]); check("o opens an indented line below", state(), "  ab\n  |\ncd")

    reset("one two three", 4)
    run(["v", "e"]); check("v selects through the motion", (tv.string as NSString).substring(with: tv.selectedRange()), "two")
    run(["d"]); check("d in visual deletes the selection", state(), "one | three")
    check("and returns to normal", tv.vim.label, "NORMAL")
    reset("a\nb\nc\n", 0)
    run(["V", "j", "y"]); check("V + j + y yanks two lines", tv.vim.register, "a\nb\n")

    // Keys through keyDown: Esc leaves insert, typing in normal mode doesn't insert text.
    func key(_ s: String, code: UInt16 = 0) {
        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: wc.window!.windowNumber,
                                 context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)!
        tv.keyDown(with: e)
    }
    reset("abc", 0)
    key("i"); key("X"); key("\u{1b}", code: 53)
    check("i, typing, Esc", state(), "|Xabc")
    check("Esc gives normal mode", tv.vim.label, "NORMAL")
    key("z"); check("unbound keys don't type in normal mode", tv.string, "Xabc")
    key("l"); key("i"); key("Y"); key("\u{1b}", code: 53)
    check("Esc steps back one, like Vim", state(), "X|Yabc")
    tv.vimOn = false
    key("q"); check("off: keys type normally", tv.string.contains("q") ? "typed" : tv.string, "typed")
    wc.close()
}
