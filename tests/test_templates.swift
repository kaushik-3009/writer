import AppKit

func testTemplates() {
    var c = DateComponents()
    c.year = 2026; c.month = 3; c.day = 5; c.hour = 9; c.minute = 7
    let d = Calendar.current.date(from: c)!
    check("moment format", Templates.dateFormat(fromMoment: "YYYY-MM-DD"), "yyyy-MM-dd")
    check("moment weekday and literal", Templates.dateFormat(fromMoment: "dddd [at] HH:mm"), "EEEE 'at' HH:mm")
    check("fill-ins", Templates.fill("# {{title}}\n{{date}} {{time}} {{ date:YYYY/MM/DD }} {{date:ddd D}}", title: "Plan", date: d),
          "# Plan\n2026-03-05 09:07 2026/03/05 \(DateFormatter.weekday(d)) 5")
    check("unknown braces stay", Templates.fill("{{nope}} {{title}}", title: "T", date: d), "{{nope}} T")

    _ = NSApplication.shared
    let raw = FileManager.default.temporaryDirectory.appendingPathComponent("writer-tpl-\(getpid())")
    try? FileManager.default.createDirectory(at: raw.appendingPathComponent("Templates"), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: raw) }
    try? "# {{title}}\n".write(to: raw.appendingPathComponent("Templates/B.md"), atomically: true, encoding: .utf8)
    try? "x".write(to: raw.appendingPathComponent("Templates/A.md"), atomically: true, encoding: .utf8)
    let v = Vault(root: raw)
    defer { UserDefaults.standard.removeObject(forKey: "tabs:" + v.root.path) }
    check("templates listed by name", Templates.list(in: v).map(\.lastPathComponent).joined(separator: " "), "A.md B.md")
    let wc = MainWindowController(vault: v)
    _ = wc.window
    let u = wc.createFromTemplate(Templates.list(in: v)[1], named: "Weekly", in: v.root)
    check("note created from template", u.map { Vault.read($0) ?? "" } ?? "nil", "# Weekly\n")
    check("and opened", wc.editor.url?.lastPathComponent ?? "", "Weekly.md")
    wc.window?.close()
}

extension DateFormatter {
    static func weekday(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "EEE"; return f.string(from: d)
    }
}
