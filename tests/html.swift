import AppKit

func testHTML() {
    func body(_ md: String) -> String {
        let h = MarkdownHTML.render(md)
        let a = h.range(of: "<body>\n")!, b = h.range(of: "\n</body>", options: .backwards)!
        return String(h[a.upperBound..<b.lowerBound])
    }
    check("html heading", body("# Hi *there*"), "<h1>Hi <em>there</em></h1>")
    check("html paragraph inline", body("**b** ==m== `x<y` [[Note|alias]] [a](http://x.y)"),
          "<p><strong>b</strong> <mark>m</mark> <code>x&lt;y</code> <a class=\"wiki\" href=\"Note.md\">alias</a> <a href=\"http://x.y\">a</a></p>")
    check("html list + task", body("- a\n- [x] done"),
          "<ul>\n<li>a\n</li>\n<li class=\"task\"><input type=\"checkbox\" disabled checked> <s>done</s>\n</li></ul>")
    check("html nested list", body("- a\n\t- b"), "<ul>\n<li>a\n<ul>\n<li>b\n</li></ul>\n</li></ul>")
    check("html code fence", body("```swift\nlet a = 1 < 2\n```"), "<pre><code class=\"language-swift\">let a = 1 &lt; 2</code></pre>")
    check("html quote", body("> hi"), "<blockquote><p>hi</p></blockquote>")
    check("html front matter dropped", body("---\ntitle: x\n---\nText"), "<p>Text</p>")
    check("html table", body("| a | b |\n|---|---|\n| 1 | **2** |"),
          "<table><thead><tr><th>a</th><th>b</th></tr></thead><tbody><tr><td>1</td><td><strong>2</strong></td></tr></tbody></table>")
    check("html tag + url", body("#tag see https://a.b/c."), "<p><span class=\"tag\">#tag</span> see <a href=\"https://a.b/c\">https://a.b/c</a>.</p>")
}

func testRichText() {
    let html = MarkdownHTML.render("# Title\n\nSome **bold** text.")
    let a = NSAttributedString(html: Data(html.utf8), options: [.characterEncoding: String.Encoding.utf8.rawValue],
                               documentAttributes: nil)
    check("html converts to rich text", a?.string.trimmingCharacters(in: .whitespacesAndNewlines) ?? "nil", "Title\nSome bold text.")
}

func testHighlighterBits() {
    let ns = "| a | b |\n|---|---|\n| 1 | 2 |\n\n---\n" as NSString
    func matches(_ r: NSRegularExpression) -> Int { r.numberOfMatches(in: ns as String, range: NSRange(location: 0, length: ns.length)) }
    check("table rows match", String(matches(MarkdownHighlighter.table)), "3")
    check("table rule matches only the header rule", String(matches(MarkdownHighlighter.tableRule)), "1")
}
