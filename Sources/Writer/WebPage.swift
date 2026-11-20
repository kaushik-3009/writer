import AppKit

/// File ▸ Publish as Web Page: one self-contained HTML file for any static host.
/// Pictures are embedded, links to other notes become plain text (they aren't published),
/// and the page follows the reader's light or dark mode, in your accent colour.
enum WebPage {
    struct Meta {
        var title: String
        var date: Date?
        var words: Int
        var accent: String   // CSS colour
    }

    /// `doc` is a full document from `MarkdownHTML.render`; `image` turns a local picture path into a file.
    static func make(from doc: String, meta: Meta, image: (String) -> URL?) -> String {
        var body = Self.body(of: doc)
        body = embedImages(body, image)
        body = unlinkNotes(body)
        // Use the note's own first heading as the page title when it has one.
        let startsWithTitle = body.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<h1")
        let f = DateFormatter()
        f.dateStyle = .long
        let minutes = max(1, Int((Double(meta.words) / 230).rounded()))
        let byline = [meta.date.map { f.string(from: $0) }, "\(minutes) min read"].compactMap { $0 }.joined(separator: " · ")
        let header = startsWithTitle ? "" : "<h1>\(MarkdownHTML.escape(meta.title))</h1>\n"
        let lead = startsWithTitle ? insertByline(body, byline) : header + "<p class=\"byline\">\(byline)</p>\n" + body
        return """
        <!doctype html>
        <html lang="en"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(MarkdownHTML.escape(meta.title))</title>
        <meta property="og:title" content="\(MarkdownHTML.escape(meta.title))">
        <meta name="description" content="\(MarkdownHTML.escape(summary(body)))">
        <meta name="color-scheme" content="light dark">
        <style>
        :root { --text: #1d1d1f; --muted: #6e6e73; --bg: #ffffff; --soft: #f4f4f6; --line: #e3e3e8; --accent: \(meta.accent); }
        @media (prefers-color-scheme: dark) {
          :root { --text: #ececef; --muted: #9a9aa2; --bg: #18191d; --soft: #23242a; --line: #2c2d33; }
        }
        * { box-sizing: border-box; }
        html { background: var(--bg); }
        body { font: 17px/1.7 -apple-system, BlinkMacSystemFont, "Inter", "Segoe UI", "Helvetica Neue", sans-serif;
               color: var(--text); background: var(--bg); max-width: 700px; margin: 0 auto; padding: 72px 22px 96px;
               -webkit-font-smoothing: antialiased; text-rendering: optimizeLegibility; }
        h1, h2, h3, h4, h5, h6 { line-height: 1.25; letter-spacing: -.01em; margin: 1.8em 0 .5em; }
        h1 { font-size: 2.1em; letter-spacing: -.025em; margin-top: 0; }
        h2 { font-size: 1.45em; } h3 { font-size: 1.2em; }
        .byline { color: var(--muted); font-size: .9em; margin: -.4em 0 2.4em; }
        p, ul, ol, blockquote, pre, table { margin: 0 0 1.1em; }
        a { color: var(--accent); text-decoration: none; border-bottom: 1px solid color-mix(in srgb, var(--accent) 35%, transparent); }
        a:hover { border-bottom-color: var(--accent); }
        .tag { color: var(--accent); }
        .wiki { border-bottom: 1px dashed var(--line); }
        pre { background: var(--soft); border-radius: 10px; padding: 14px 16px; overflow-x: auto; font-size: .88em; line-height: 1.55; }
        code { font: .9em ui-monospace, "SF Mono", Menlo, monospace; background: var(--soft); border-radius: 5px; padding: 1px 5px; }
        pre code { background: none; padding: 0; font-size: 1em; }
        blockquote { padding: 2px 0 2px 18px; border-left: 3px solid var(--accent); color: var(--muted); }
        mark { background: color-mix(in srgb, #ffd60a 45%, transparent); color: inherit; border-radius: 3px; padding: 0 2px; }
        li { margin: .25em 0; }
        li.task { list-style: none; margin-left: -1.4em; }
        li.task input { accent-color: var(--accent); margin-right: .5em; }
        hr { border: 0; border-top: 1px solid var(--line); margin: 2.6em 0; }
        img { max-width: 100%; height: auto; border-radius: 8px; }
        img.figure { border-radius: 0; }
        @media (prefers-color-scheme: dark) { img.figure { filter: invert(1) hue-rotate(180deg); } }
        table { border-collapse: collapse; width: 100%; font-size: .94em; display: block; overflow-x: auto; }
        th, td { border-bottom: 1px solid var(--line); padding: 8px 12px; text-align: left; }
        th { font-weight: 600; }
        details { margin: 0 0 1.1em; }
        footer { margin-top: 4em; padding-top: 1.4em; border-top: 1px solid var(--line); color: var(--muted); font-size: .82em; }
        @media print { body { padding: 0; } a { border: 0; } }
        </style></head><body>
        <article>
        \(lead)
        </article>
        </body></html>
        """
    }

    /// The `<body>` of a rendered document.
    static func body(of doc: String) -> String {
        guard let a = doc.range(of: "<body>"), let b = doc.range(of: "</body>", options: .backwards), a.upperBound <= b.lowerBound
        else { return doc }
        return String(doc[a.upperBound..<b.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let imgSrc = try! NSRegularExpression(pattern: #"(<img\b[^>]*?\bsrc=")([^"]+)(")"#)
    private static let wiki = try! NSRegularExpression(pattern: #"<a class="wiki" href="[^"]*">(.*?)</a>"#)
    private static let tags = try! NSRegularExpression(pattern: #"<[^>]+>"#)

    /// Local pictures become data URIs so the page is one file. Web and data URLs are left alone.
    static func embedImages(_ html: String, _ image: (String) -> URL?) -> String {
        let ns = html as NSString
        var out = ""
        var last = 0
        for m in imgSrc.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let src = ns.substring(with: m.range(at: 2))
            out += ns.substring(with: NSRange(location: last, length: m.range(at: 2).location - last))
            let lower = src.lowercased()
            if lower.hasPrefix("data:") || lower.hasPrefix("http:") || lower.hasPrefix("https:") {
                out += src
            } else if let url = image(src.removingPercentEncoding ?? src), let data = try? Data(contentsOf: url) {
                out += "data:\(mime(url));base64," + data.base64EncodedString()
            } else {
                out += src
            }
            last = m.range(at: 2).location + m.range(at: 2).length
        }
        out += ns.substring(from: last)
        return out
    }

    static func mime(_ url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "svg": return "image/svg+xml"
        case "heic": return "image/heic"
        default: return "image/png"
        }
    }

    /// Links to other notes point at files that won't exist online, so they become plain text.
    static func unlinkNotes(_ html: String) -> String {
        wiki.stringByReplacingMatches(in: html, range: NSRange(location: 0, length: (html as NSString).length),
                                      withTemplate: "<span class=\"wiki\">$1</span>")
    }

    private static func insertByline(_ body: String, _ byline: String) -> String {
        guard let end = body.range(of: "</h1>") else { return body }
        return body.replacingCharacters(in: end, with: "</h1>\n<p class=\"byline\">\(byline)</p>")
    }

    /// The first paragraph as plain text, for the page description.
    static func summary(_ body: String) -> String {
        guard let a = body.range(of: "<p>"), let b = body.range(of: "</p>", range: a.upperBound..<body.endIndex) else { return "" }
        let text = String(body[a.upperBound..<b.lowerBound])
        let plain = tags.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "")
        return String(plain.prefix(200))
    }

    /// A CSS hex colour for an NSColor, as it looks in light mode.
    static func css(_ color: NSColor) -> String {
        var out = "#3a5ccc"
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            guard let c = color.usingColorSpace(.sRGB) else { return }
            out = String(format: "#%02x%02x%02x", Int((c.redComponent * 255).rounded()),
                         Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
        }
        return out
    }

    /// A file-name-friendly version of a title.
    static func slug(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased()
        let parts = folded.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        return parts.isEmpty ? "note" : parts.joined(separator: "-")
    }
}
