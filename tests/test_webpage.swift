import AppKit

func testWebPage() {
    let raw = FileManager.default.temporaryDirectory.appendingPathComponent("writer-web-\(getpid())")
    try? FileManager.default.createDirectory(at: raw, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: raw) }
    let png = raw.appendingPathComponent("pic.png")
    try? Data([0x89, 0x50, 0x4E, 0x47]).write(to: png)
    let md = "---\ntitle: Hi\n---\n# Hello\n\nFirst *para* with [[Other]] and ![[pic.png]] and ![x](https://e.com/a.png).\n"
    let doc = MarkdownHTML.render(md, title: "Hello")
    let page = WebPage.make(from: doc, meta: .init(title: "Hello", date: nil, words: 600, accent: "#ff0000")) {
        $0 == "pic.png" ? png : nil
    }
    check("local pictures are embedded", page.contains("src=\"data:image/png;base64,iVBORw==\"") ? "ok" : page, "ok")
    check("web pictures are left alone", page.contains("src=\"https://e.com/a.png\"") ? "ok" : "no", "ok")
    check("note links become text", page.contains("<span class=\"wiki\">Other</span>") && !page.contains("Other.md") ? "ok" : "no", "ok")
    check("byline after the title", page.contains("</h1>\n<p class=\"byline\">3 min read</p>") ? "ok" : "no", "ok")
    check("only one title", "\(page.components(separatedBy: "<h1").count - 1)", "1")
    check("accent colour", page.contains("--accent: #ff0000") ? "ok" : "no", "ok")
    check("description from the first paragraph", page.contains("content=\"First para with Other and  and .\"") ? "ok" : "no", "ok")
    check("adds a title when the note has none",
          WebPage.make(from: MarkdownHTML.render("Just text", title: nil), meta: .init(title: "T", date: nil, words: 2, accent: "red")) { _ in nil }
            .contains("<h1>T</h1>") ? "ok" : "no", "ok")
    check("slug", WebPage.slug("Café: Notes & Ideas!"), "cafe-notes-ideas")
}
