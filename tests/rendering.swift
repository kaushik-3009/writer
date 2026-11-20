import AppKit

func testFigures() {
    do {
    func inline(_ s: String) -> [String] {
        let ns = s as NSString
        return MarkdownHighlighter.inlineMath.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)) }
    }
    check("inline math", inline("so $e^{i\\pi}$ and $x$.").joined(separator: ","), "e^{i\\pi},x")
    check("prices are not math", inline("costs $5 and $10 today").joined(separator: ","), "")
    check("escaped dollar is not math", inline("a \\$5 and \\$6").joined(separator: ","), "")
    check("$$ is not inline math", inline("$$x$$").joined(separator: ","), "")

    let text = "Intro\n\n$$\nx^2\n$$\n\n```mermaid\ngraph LR\n A --> B\n```\n\n$$y$$\nEnd\n"
    let ts = NSTextStorage(string: text)
    let h = MarkdownHighlighter(theme: Theme(size: 16))
    var sel = NSRange(location: 0, length: 0)
    h.selection = { sel }
    ts.delegate = h
    h.highlightAll(ts)
    let ns = text as NSString
    check("$$ block is a fence", String(h.fences.count), "2")
    check("kinds", (0..<h.fences.count).map { "\(h.figureKind($0, ns)!)" }.joined(separator: ","), "blockMath,mermaid")
    check("fence body", h.fenceBody(h.fences[0], ns), "x^2\n")

    // Wait for the hidden web view to render all three figures.
    var rendered = 0
    let obs = NotificationCenter.default.addObserver(forName: .writerFigureRendered, object: nil, queue: nil) { _ in rendered += 1 }
    let deadline = Date().addingTimeInterval(20)
    while rendered < 3 && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    NotificationCenter.default.removeObserver(obs)
    h.highlightAll(ts)
    func figures() -> Int {
        var n = 0
        ts.enumerateAttribute(.writerFigure, in: NSRange(location: 0, length: ts.length)) { v, _, _ in if v != nil { n += 1 } }
        return n
    }
    check("three figures render", String(figures()), "3")
    // Caret inside the math block: it shows as source again, as a whole.
    sel = NSRange(location: ns.range(of: "x^2").location, length: 0)
    h.refresh(ts, [sel])
    check("editing a block shows its source", String(figures()), "2")
    check("whole block expands", ts.attribute(.writerHidden, at: ns.range(of: "$$\nx").location + 3, effectiveRange: nil) == nil ? "shown" : "hidden", "shown")
    sel = NSRange(location: 0, length: 0)
    h.refresh(ts, [NSRange(location: ns.range(of: "x^2").location, length: 0)])
    check("leaving collapses it again", String(figures()), "3")

    // Bad TeX stays as source.
    let bad = FigureRenderer.Request(kind: .blockMath, source: "\\frac{", dark: false, size: 16)
    _ = FigureRenderer.shared.figure(bad)
    let d2 = Date().addingTimeInterval(10)
    while !FigureRenderer.shared.hasFailed(bad) && Date() < d2 { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    check("bad TeX fails cleanly", FigureRenderer.shared.hasFailed(bad) ? "failed" : "?", "failed")
}

    // HTML export
    func body(_ md: String, _ f: MarkdownHTML.FigureHTML? = nil) -> String {
        let h = MarkdownHTML.render(md, title: nil, figures: f)
        let a = h.range(of: "<body>\n")!, b = h.range(of: "\n</body>", options: .backwards)!
        return String(h[a.upperBound..<b.lowerBound])
    }
    check("raw html block passes through", body("<details>\n<summary>More</summary>\n</details>\n\nAfter"),
          "<details>\n<summary>More</summary>\n</details>\n<p>After</p>")
    check("inline tags kept, text escaped", body("Press <kbd>⌘</kbd> & go < 5"), "<p>Press <kbd>⌘</kbd> &amp; go &lt; 5</p>")
    check("math without figures shows source", body("so $x<1$ ok"), "<p>so <span class=\"math\">$x&lt;1$</span> ok</p>")
    check("math block source", body("$$\na+b\n$$"), "<pre class=\"math\">$$\na+b\n$$</pre>")
    let fig: MarkdownHTML.FigureHTML = { k, s in "[\(k.rawValue):\(s)]" }
    check("figures substituted", body("$a$ and\n\n$$b$$\n\n```mermaid\ngraph LR\n```", fig),
          "<p>[m:a] and</p>\n<p class=\"math\">[M:b]</p>\n<p class=\"diagram\">[d:graph LR]</p>")
    check("figure sources", MarkdownHTML.figureSources("$a$\n\n$$\nb\n$$").map { "\($0.0.rawValue)\($0.1)" }.joined(separator: ","), "ma,Mb")
}
