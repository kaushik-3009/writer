import AppKit

func testQuickNew() {
    _ = NSApplication.shared
    let raw = FileManager.default.temporaryDirectory.appendingPathComponent("writer-new-\(getpid())")
    try? FileManager.default.createDirectory(at: raw.appendingPathComponent("Projects"), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: raw) }
    try? "a".write(to: raw.appendingPathComponent("Projects/A.md"), atomically: true, encoding: .utf8)
    let v = Vault(root: raw)
    defer { UserDefaults.standard.removeObject(forKey: "tabs:" + v.root.path) }
    let wc = MainWindowController(vault: v)
    _ = wc.window
    wc.open(v.root.appendingPathComponent("Projects/A.md"))
    func pump() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    func names(_ dir: String) -> String {
        ((try? FileManager.default.contentsOfDirectory(atPath: raw.appendingPathComponent(dir).path)) ?? []).sorted().joined(separator: ",")
    }

    wc.quickNewNote(in: v.root.appendingPathComponent("Projects", isDirectory: true))
    check("new note is made at once, beside the current one", names("Projects"), "A.md,Untitled.md")
    check("and opened", wc.editor.url?.lastPathComponent ?? "nil", "Untitled.md")
    guard let r = wc.sidebar.renaming else { check("its name is being edited", "no", "yes"); return }
    check("its name is being edited", r.field.stringValue, "Untitled")
    r.field.stringValue = "Plan"
    NotificationCenter.default.post(name: NSControl.textDidEndEditingNotification, object: r.field)
    pump()
    check("Return renames it", names("Projects"), "A.md,Plan.md")
    check("and the open note follows", wc.editor.url?.lastPathComponent ?? "nil", "Plan.md")
    check("typing goes to the editor next", wc.window?.firstResponder === wc.editor.textView ? "editor" : "elsewhere", "editor")

    wc.quickNewNote(in: v.root.appendingPathComponent("Projects", isDirectory: true))
    if let r = wc.sidebar.renaming {
        NotificationCenter.default.post(name: NSControl.textDidEndEditingNotification, object: r.field)
        pump()
    }
    check("leaving the name keeps Untitled", names("Projects"), "A.md,Plan.md,Untitled.md")

    wc.quickNewFolder(in: v.root)
    if let r = wc.sidebar.renaming {
        r.field.stringValue = "Ideas"
        NotificationCenter.default.post(name: NSControl.textDidEndEditingNotification, object: r.field)
        pump()
    }
    check("new folder, named in place", names(""), "Ideas,Projects")
    wc.close()
}
