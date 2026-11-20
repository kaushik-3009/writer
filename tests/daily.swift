import AppKit

func testDaily() {
    _ = NSApplication.shared
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("writer-daily-\(getpid())")
    try? FileManager.default.createDirectory(at: dir.appendingPathComponent("Templates"), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    try? "# {{date}}\n\n- [ ] \n".write(to: dir.appendingPathComponent("Templates/Daily.md"), atomically: true, encoding: .utf8)
    let saved = (UserDefaults.standard.object(forKey: "dailyFolder"), UserDefaults.standard.object(forKey: "dailyTemplate"))
    UserDefaults.standard.removeObject(forKey: "dailyFolder")
    UserDefaults.standard.removeObject(forKey: "dailyTemplate")
    defer {
        UserDefaults.standard.set(saved.0, forKey: "dailyFolder")
        UserDefaults.standard.set(saved.1, forKey: "dailyTemplate")
    }
    let wc = MainWindowController(vault: Vault(root: dir))
    _ = wc.window
    wc.openToday(nil)
    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
    let today = f.string(from: Date())
    let path = dir.appendingPathComponent("Journal/\(today).md").path
    check("daily note created in Journal/", String(FileManager.default.fileExists(atPath: path)), "true")
    check("daily note uses the template", (try? String(contentsOfFile: path, encoding: .utf8)) ?? "", "# \(today)\n\n- [ ] \n")
    wc.window?.close()
}
