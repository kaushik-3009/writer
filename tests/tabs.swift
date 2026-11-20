import AppKit

func testTabs() {
    _ = NSApplication.shared
    let raw = FileManager.default.temporaryDirectory.appendingPathComponent("writer-tabs-\(getpid())")
    try? FileManager.default.createDirectory(at: raw.appendingPathComponent("Sub"), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: raw) }
    for n in ["A", "B", "C", "Sub/A"] {
        try? "# \(n)\n\n## Two\ntext\n```\n# not a heading\n```\n".write(to: raw.appendingPathComponent(n + ".md"), atomically: true, encoding: .utf8)
    }
    let v = Vault(root: raw)
    let dir = v.root
    UserDefaults.standard.removeObject(forKey: "tabs:" + dir.path)
    UserDefaults.standard.removeObject(forKey: "lastNote:" + dir.path)
    defer { UserDefaults.standard.removeObject(forKey: "tabs:" + dir.path) }
    let wc = MainWindowController(vault: v)
    _ = wc.window
    func names() -> String {
        wc.tabs.enumerated().map { i, u in (i == wc.activeTab ? "*" : "") + v.relativePath(u) }.joined(separator: " ")
    }
    let a = dir.appendingPathComponent("A.md"), b = dir.appendingPathComponent("B.md")
    let c = dir.appendingPathComponent("C.md"), sa = dir.appendingPathComponent("Sub/A.md")
    wc.open(a)
    check("first note gets a tab", names(), "*A.md")
    wc.open(b)
    check("opening replaces the current tab", names(), "*B.md")
    wc.open(c, newTab: true)
    check("new tab goes after the current one", names(), "B.md *C.md")
    wc.open(b)
    check("an open note switches to its tab", names(), "*B.md C.md")
    wc.open(sa, newTab: true)
    check("new tab inserted after the active one", names(), "B.md *Sub/A.md C.md")
    wc.nextTab(nil)
    check("next tab", names(), "B.md Sub/A.md *C.md")
    wc.nextTab(nil)
    check("next tab wraps", names(), "*B.md Sub/A.md C.md")
    wc.previousTab(nil)
    check("previous tab wraps", names(), "B.md Sub/A.md *C.md")
    check("editor follows the active tab", v.relativePath(wc.editor.url!), "C.md")
    wc.closeTab(at: 2)
    check("closing the last tab activates its left neighbour", names(), "B.md *Sub/A.md")
    check("editor shows the new active tab", v.relativePath(wc.editor.url!), "Sub/A.md")
    wc.closeTab(at: 0)
    check("closing an inactive tab keeps the active one", names(), "*Sub/A.md")
    let saved = UserDefaults.standard.stringArray(forKey: "tabs:" + dir.path) ?? []
    check("tabs are saved", saved.map { v.relativePath(URL(fileURLWithPath: $0)) }.joined(separator: " "), "Sub/A.md")

    // Outline: headings outside code fences.
    wc.togglePane(.outline)
    wc.inspector.outline.update(wc.editor.storage.string as NSString, fences: wc.editor.highlighter.fences)
    check("outline lists headings, skipping fences",
          wc.inspector.outline.headings.map { "\($0.level):\($0.title)" }.joined(separator: " "), "1:Sub/A 2:Two")

    // Reopening restores the tabs.
    wc.open(a, newTab: true)
    wc.window?.close()
    let wc2 = MainWindowController(vault: Vault(root: dir))
    _ = wc2.window
    check("tabs restored on reopen", wc2.tabs.map { $0.lastPathComponent }.joined(separator: " ") + " active \(wc2.activeTab)", "A.md A.md active 1")
    wc2.window?.close()
}
