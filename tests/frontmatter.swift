import AppKit

func testProperties() {
    // Parsing the simple kinds of front matter.
    let fm = FrontMatter.parse("title: Hello\ntags: [a, \"b\"]\naliases:\n  - One\n  - Two\nempty:\nstatus: 'draft'")
    check("front matter parses", fm.map { "\($0.fields.count)" } ?? "nil", "5")
    check("inline list", fm?.fields[1].value == .list(["a", "b"]) ? "ok" : "\(String(describing: fm?.fields[1]))", "ok")
    check("block list", fm?.fields[2].value == .list(["One", "Two"]) ? "ok" : "\(String(describing: fm?.fields[2]))", "ok")
    check("bare key is empty text", fm?.fields[3].value == .text("") ? "ok" : "\(String(describing: fm?.fields[3]))", "ok")
    check("quotes are stripped", fm?.fields[4].value == .text("draft") ? "ok" : "no", "ok")
    check("tags as a string become a list", FrontMatter.parse("tags: x, y")?.fields.first?.value == .list(["x", "y"]) ? "ok" : "no", "ok")
    check("serialize", fm?.serialize() ?? "",
          "title: Hello\ntags:\n  - a\n  - b\naliases:\n  - One\n  - Two\nempty:\nstatus: draft")
    check("round trip", FrontMatter.parse(fm!.serialize()) == fm ? "ok" : "no", "ok")
    check("colons get quoted", FrontMatter(fields: [.init(key: "t", value: .text("a: b"))]).serialize(), "t: \"a: b\"")
    check("nested maps are read-only", FrontMatter.parse("a:\n  b: c") == nil ? "nil" : "parsed", "nil")
    check("block strings are read-only", FrontMatter.parse("a: |\n  text") == nil ? "nil" : "parsed", "nil")
    check("template fill-ins are plain values", FrontMatter.parse("date: {{date}}")?.fields.first?.value == .text("{{date}}") ? "ok" : "no", "ok")
    check("split finds the body", FrontMatter.split("---\na: 1\n---\nText" as NSString)?.body ?? "nil", "a: 1")

    // Writing through the window controller: add, replace, remove — each undoable.
    _ = NSApplication.shared
    let raw = FileManager.default.temporaryDirectory.appendingPathComponent("writer-props-\(getpid())")
    try? FileManager.default.createDirectory(at: raw, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: raw) }
    try? "# Note\nBody\n".write(to: raw.appendingPathComponent("N.md"), atomically: true, encoding: .utf8)
    let v = Vault(root: raw)
    defer { UserDefaults.standard.removeObject(forKey: "tabs:" + v.root.path) }
    let wc = MainWindowController(vault: v)
    _ = wc.window
    wc.open(v.root.appendingPathComponent("N.md"))
    wc.writeFrontMatter(FrontMatter(fields: [.init(key: "a", value: .text("1"))]))
    check("can undo a property edit", wc.editor.textView.undoManager?.undoActionName ?? "", "Edit Properties")
    wc.editor.textView.undoManager?.undo()
    check("undo removes it again", wc.editor.storage.string, "# Note\nBody\n")
    wc.writeFrontMatter(FrontMatter(fields: [.init(key: "status", value: .text("draft"))]))
    check("adds a block at the top", wc.editor.storage.string, "---\nstatus: draft\n---\n\n# Note\nBody\n")
    wc.writeFrontMatter(FrontMatter(fields: [.init(key: "tags", value: .list(["x"]))]))
    check("replaces the block", wc.editor.storage.string, "---\ntags:\n  - x\n---\n\n# Note\nBody\n")
    wc.writeFrontMatter(FrontMatter())
    check("removing every field removes the block", wc.editor.storage.string, "# Note\nBody\n")
    wc.window?.close()
}
