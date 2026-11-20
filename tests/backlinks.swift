import Foundation

func testBacklinks() {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("writer-bl-\(getpid())")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    func write(_ n: String, _ t: String) { try? t.write(to: dir.appendingPathComponent(n), atomically: true, encoding: .utf8) }
    write("Garden.md", "# Garden\n")
    write("Linked.md", "I love my [[Garden]].\n")
    write("Mentions.md", "The garden needs water. Also gardening is fun.\n")
    write("Neither.md", "Nothing here. [[Gardener]] is another note.\n")
    let v = Vault(root: dir)
    var result: [Vault.Match]?
    v.backlinks(to: v.files.first { $0.lastPathComponent == "Garden.md" }!) { result = $0 }
    let deadline = Date().addingTimeInterval(5)
    while result == nil, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    let r = result ?? []
    check("linked mention found", r.filter(\.linked).map { $0.url.lastPathComponent }.joined(), "Linked.md")
    check("unlinked mention found (whole word, outside links)",
          r.filter { !$0.linked }.map { $0.url.lastPathComponent }.joined(separator: ","), "Mentions.md")
    check("unlinked counts only whole words", String(r.filter { !$0.linked }.count), "1")
}

func testMove() {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent("writer-mv-\(getpid())")
    try? fm.createDirectory(at: dir.appendingPathComponent("A/Inner"), withIntermediateDirectories: true)
    try? fm.createDirectory(at: dir.appendingPathComponent("B"), withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    try? "x".write(to: dir.appendingPathComponent("Note.md"), atomically: true, encoding: .utf8)
    try? "y".write(to: dir.appendingPathComponent("B/Note.md"), atomically: true, encoding: .utf8)
    let v = Vault(root: dir)
    let note = v.files.first { v.relativePath($0) == "Note.md" }!
    let b = v.dirs.first { v.relativePath($0) == "B" }!
    let moved = try? v.move(note, into: b)
    check("move renames on collision", moved.map { v.relativePath($0) } ?? "failed", "B/Note 1.md")
    let a = v.dirs.first { v.relativePath($0) == "A" }!
    let inner = v.dirs.first { v.relativePath($0) == "A/Inner" }!
    check("folder can't move into itself", String((try? v.move(a, into: inner)) == nil), "true")
    let movedDir = try? v.move(inner, into: b)
    check("folder moves", movedDir.map { v.relativePath($0) } ?? "failed", "B/Inner")
}

func testAttachments() {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent("writer-att-\(getpid())")
    try? fm.createDirectory(at: dir.appendingPathComponent("Notes"), withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    let v = Vault(root: dir)
    let name = v.saveAttachment(Data([1, 2, 3]), named: "Pic", ext: "png")
    check("attachment saved", name ?? "nil", "Pic.png")
    check("second attachment numbered", v.saveAttachment(Data([1]), named: "Pic", ext: "png") ?? "nil", "Pic 1.png")
    v.rescan()
    let note = dir.appendingPathComponent("Notes/N.md")
    check("attachment resolves from attachments/", v.attachment("Pic.png|200", from: note)?.lastPathComponent ?? "nil", "Pic.png")
    check("missing attachment is nil", String(v.attachment("Nope.png", from: note) == nil), "true")
}

func testCapture() {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent("writer-cap-\(getpid())")
    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    let saved = QuickCapture.shared.vaultRoot
    QuickCapture.shared.vaultRoot = dir
    defer { QuickCapture.shared.vaultRoot = saved }
    var c = DateComponents(); c.year = 2026; c.month = 1; c.day = 2; c.hour = 9; c.minute = 5
    let when = Calendar.current.date(from: c)!
    QuickCapture.shared.append("first idea", now: when)
    QuickCapture.shared.append("second", now: when)
    let text = (try? String(contentsOf: dir.appendingPathComponent(QuickCapture.noteName + ".md"), encoding: .utf8)) ?? ""
    check("capture appends to the inbox", text,
          "# \(QuickCapture.noteName)\n- 2026-01-02 09:05 first idea\n- 2026-01-02 09:05 second\n")
}
