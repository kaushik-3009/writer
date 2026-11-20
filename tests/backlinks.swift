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
