import Foundation

/// A small Markdown → HTML converter for printing, export and "Copy as HTML".
/// Covers what Writer styles: headings, paragraphs, lists and tasks, quotes, fenced code, rules,
/// emphasis, highlights, inline code, links, wiki links, images, tags and footnote references.
enum MarkdownHTML {
    static func render(_ markdown: String, title: String? = nil) -> String {
        var body = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        // Drop YAML front matter.
        if let fm = MarkdownHighlighter.frontMatter(body as NSString) {
            body = (body as NSString).substring(from: NSMaxRange(fm))
        }
        let lines = body.components(separatedBy: "\n")
        var out: [String] = []
        var para: [String] = []
        var listStack: [String] = []      // "ul" / "ol"
        var quote: [String] = []
        var i = 0

        func flushPara() {
            guard !para.isEmpty else { return }
            out.append("<p>" + para.map(inline).joined(separator: "<br>\n") + "</p>")
            para = []
        }
        func closeLists(to depth: Int = 0) {
            while listStack.count > depth { out.append("</li></\(listStack.removeLast())>") }
        }
        func flushQuote() {
            guard !quote.isEmpty else { return }
            out.append("<blockquote>" + render(quote.joined(separator: "\n")).bodyOnly + "</blockquote>")
            quote = []
        }
        func flushAll() { flushPara(); closeLists(); flushQuote() }

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Fenced code
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flushAll()
                let fence = String(trimmed.prefix(3))
                let lang = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                i += 1
                while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(fence) {
                    code.append(lines[i]); i += 1
                }
                let cls = lang.isEmpty ? "" : " class=\"language-\(escape(lang))\""
                out.append("<pre><code\(cls)>" + escape(code.joined(separator: "\n")) + "</code></pre>")
                i += 1
                continue
            }
            // Quote
            if trimmed.hasPrefix(">") {
                flushPara(); closeLists()
                var q = String(trimmed.dropFirst())
                if q.hasPrefix(" ") { q.removeFirst() }
                quote.append(q)
                i += 1
                continue
            } else {
                flushQuote()
            }
            // Blank
            if trimmed.isEmpty { flushPara(); closeLists(); i += 1; continue }
            // Heading
            if let m = first(#"^(#{1,6})[ \t]+(.*?)[ \t#]*$"#, line) {
                flushAll()
                let level = m[1].count
                out.append("<h\(level)>\(inline(m[2]))</h\(level)>")
                i += 1
                continue
            }
            // Rule
            if first(#"^[ \t]*([-*_])(?:[ \t]*\1){2,}[ \t]*$"#, line) != nil {
                flushAll()
                out.append("<hr>")
                i += 1
                continue
            }
            // Table: a header row, a |---| rule, then rows.
            if trimmed.hasPrefix("|"), i + 1 < lines.count,
               MarkdownHighlighter.tableRule.firstMatch(in: lines[i + 1], range: NSRange(location: 0, length: (lines[i + 1] as NSString).length)) != nil {
                flushAll()
                func cells(_ l: String) -> [String] {
                    var t = l.trimmingCharacters(in: .whitespaces)
                    if t.hasPrefix("|") { t.removeFirst() }
                    if t.hasSuffix("|") { t.removeLast() }
                    return t.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                }
                var html = "<table><thead><tr>" + cells(line).map { "<th>\(inline($0))</th>" }.joined() + "</tr></thead><tbody>"
                i += 2
                while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    html += "<tr>" + cells(lines[i]).map { "<td>\(inline($0))</td>" }.joined() + "</tr>"
                    i += 1
                }
                out.append(html + "</tbody></table>")
                continue
            }
            // List item
            if let m = first(#"^([ \t]*)([-*+]|\d{1,9}[.)])[ \t]+(?:\[([ xX])\][ \t]+)?(.*)$"#, line) {
                flushPara(); flushQuote()
                let indent = m[1].replacingOccurrences(of: "\t", with: "    ").count
                let depth = indent / 4 + 1   // 4 spaces or a tab per level
                let kind = m[2].first!.isNumber ? "ol" : "ul"
                if listStack.count < depth {
                    while listStack.count < depth { out.append("<\(kind)>"); listStack.append(kind) }
                } else {
                    closeLists(to: depth)
                    if listStack.count == depth, listStack.last != kind {
                        out.append("</li></\(listStack.removeLast())><\(kind)>"); listStack.append(kind)
                    } else {
                        out.append("</li>")
                    }
                }
                var text = inline(m[4])
                if !m[3].isEmpty {
                    let checked = m[3] != " "
                    text = "<input type=\"checkbox\" disabled\(checked ? " checked" : "")> " + (checked ? "<s>\(text)</s>" : text)
                    out.append("<li class=\"task\">" + text)
                } else {
                    out.append("<li>" + text)
                }
                i += 1
                continue
            }
            closeLists()
            para.append(trimmed)
            i += 1
        }
        flushAll()
        return Doc(title: title, body: out.joined(separator: "\n")).html
    }

    // MARK: Inline

    private static let inlineRules: [(NSRegularExpression, String)] = [
        (rx(#"!\[([^\]]*)\]\(([^()\s]+)\)"#), "<img alt=\"$1\" src=\"$2\">"),
        (rx(#"!\[\[([^\]|]+)(?:\|[^\]]*)?\]\]"#), "<img alt=\"$1\" src=\"$1\">"),
        (rx(#"\[([^\[\]]+)\]\(([^()\s]+)\)"#), "<a href=\"$2\">$1</a>"),
        (rx(#"\[\[([^\]|#]+)(?:#[^\]|]*)?\|([^\]]+)\]\]"#), "<a class=\"wiki\" href=\"$1.md\">$2</a>"),
        (rx(#"\[\[([^\]|#]+)(?:#[^\]]*)?\]\]"#), "<a class=\"wiki\" href=\"$1.md\">$1</a>"),
        (rx(#"(\*\*|__)(?=\S)(.+?)(?<=\S)\1"#), "<strong>$2</strong>"),
        (rx(#"(?<![*_\w])([*_])(?![*_\s])(.+?)(?<![*_\s])\1(?![*_\w])"#), "<em>$2</em>"),
        (rx(#"~~(?=\S)(.+?)(?<=\S)~~"#), "<del>$1</del>"),
        (rx(#"==(?=\S)(.+?)(?<=\S)=="#), "<mark>$1</mark>"),
        (rx(#"\[\^([^\]\s]+)\]"#), "<sup>$1</sup>"),
        (rx(#"(?<![\w"=/>])(https?://[^\s<>()\[\]"]*[^\s<>()\[\]".,;:!?'])"#), "<a href=\"$1\">$1</a>"),
        (rx(#"(?<![\p{L}\p{N}_#&/;])(#[\p{L}_][\p{L}\p{N}_/-]*)"#), "<span class=\"tag\">$1</span>"),
    ]

    static func inline(_ s: String) -> String {
        // Code spans first, so nothing inside them is formatted.
        var codes: [String] = []
        var text = ""
        var rest = Substring(s)
        while let open = rest.firstIndex(of: "`"),
              let close = rest[rest.index(after: open)...].firstIndex(of: "`") {
            text += escape(String(rest[..<open]))
            codes.append("<code>" + escape(String(rest[rest.index(after: open)..<close])) + "</code>")
            text += "\u{0}\(codes.count - 1)\u{0}"
            rest = rest[rest.index(after: close)...]
        }
        text += escape(String(rest))
        for (r, template) in inlineRules {
            text = r.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length),
                                              withTemplate: template)
        }
        for (n, c) in codes.enumerated() { text = text.replacingOccurrences(of: "\u{0}\(n)\u{0}", with: c) }
        return text
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    // MARK: Helpers

    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }

    private static var cache: [String: NSRegularExpression] = [:]
    private static func first(_ pattern: String, _ s: String) -> [String]? {
        let r = cache[pattern] ?? rx(pattern)
        cache[pattern] = r
        let ns = s as NSString
        guard let m = r.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
    }

    struct Doc {
        let title: String?
        let body: String
        var html: String {
            """
            <!doctype html>
            <html><head><meta charset="utf-8">
            <title>\(escape(title ?? "Note"))</title>
            <style>
            body { font: 15px/1.6 -apple-system, BlinkMacSystemFont, "Helvetica Neue", sans-serif; color: #1d1d1f;
                   max-width: 680px; margin: 40px auto; padding: 0 20px; }
            h1, h2, h3, h4, h5, h6 { line-height: 1.25; margin: 1.4em 0 .4em; }
            h1 { font-size: 1.75em; } h2 { font-size: 1.4em; } h3 { font-size: 1.2em; }
            pre { background: #f4f4f6; border-radius: 8px; padding: 12px 14px; overflow-x: auto; }
            code { font: .9em ui-monospace, Menlo, monospace; background: #f4f4f6; border-radius: 4px; padding: 1px 4px; }
            pre code { background: none; padding: 0; }
            blockquote { margin: 1em 0; padding-left: 14px; border-left: 3px solid #d0d0d6; color: #555; }
            mark { background: #fff1a8; border-radius: 3px; padding: 0 2px; }
            a { color: #3a5ccc; text-decoration: none; }
            .tag { color: #3a5ccc; }
            li.task { list-style: none; margin-left: -1.3em; }
            hr { border: 0; border-top: 1px solid #ddd; margin: 2em 0; }
            img { max-width: 100%; }
            table { border-collapse: collapse; margin: 1em 0; }
            th, td { border: 1px solid #ddd; padding: 6px 10px; text-align: left; }
            th { background: #f7f7f9; }
            </style></head><body>
            \(body)
            </body></html>
            """
        }
    }
}

private extension String {
    /// The <body> contents of a rendered document (used for nested quotes).
    var bodyOnly: String {
        guard let a = range(of: "<body>\n"), let b = range(of: "\n</body>", options: .backwards) else { return self }
        return String(self[a.upperBound..<b.lowerBound])
    }
}
