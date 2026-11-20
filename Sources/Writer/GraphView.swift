import AppKit

/// The link graph: notes are dots, [[links]] are lines. The layout is computed once, off the main
/// thread (a force simulation with a spatial grid, so it scales to thousands of notes), then drawn
/// statically. Scroll or pinch to zoom, drag to pan, click a dot to open the note.
struct LinkGraph {
    var nodes: [URL]
    var titles: [String]
    var edges: [(Int, Int)]
    var degree: [Int]

    /// Builds the graph from the vault's [[wiki links]] and [text](note.md) links.
    static func build(_ vault: Vault, completion: @escaping (LinkGraph) -> Void) {
        let files = vault.files
        let titles = files.map { vault.title($0) }
        var index: [String: Int] = [:]
        for (i, t) in titles.enumerated() where index[t.lowercased()] == nil { index[t.lowercased()] = i }
        let rx = try! NSRegularExpression(pattern: #"\[\[([^\[\]|#\n]+)|\]\(([^()\s]+)\.md\)"#)
        vault.allLinks(rx) { pairs in
            var seen = Set<Int>()
            var edges: [(Int, Int)] = []
            var degree = [Int](repeating: 0, count: files.count)
            let pos = Dictionary(files.enumerated().map { ($1.path, $0) }, uniquingKeysWith: { a, _ in a })
            for (from, target) in pairs {
                guard let a = pos[from.path] else { continue }
                var name = (target.removingPercentEncoding ?? target).trimmingCharacters(in: .whitespaces).lowercased()
                if let slash = name.lastIndex(of: "/") { name = String(name[name.index(after: slash)...]) }
                if name.hasSuffix(".md") { name.removeLast(3) }
                guard let b = index[name], b != a else { continue }
                let key = min(a, b) * files.count + max(a, b)
                guard seen.insert(key).inserted else { continue }
                edges.append((a, b))
                degree[a] += 1
                degree[b] += 1
            }
            completion(LinkGraph(nodes: files, titles: titles, edges: edges, degree: degree))
        }
    }

    /// Only `center` and notes within `hops` links of it.
    func local(around center: Int, hops: Int = 2) -> LinkGraph {
        var adj = [[Int]](repeating: [], count: nodes.count)
        for (a, b) in edges { adj[a].append(b); adj[b].append(a) }
        var keep: [Int: Int] = [center: 0]
        var frontier = [center]
        for _ in 0..<hops {
            var next: [Int] = []
            for n in frontier { for m in adj[n] where keep[m] == nil { keep[m] = keep.count; next.append(m) } }
            frontier = next
        }
        let order = keep.sorted { $0.value < $1.value }.map(\.key)
        let map = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        let e = edges.compactMap { (a, b) -> (Int, Int)? in
            guard let x = map[a], let y = map[b] else { return nil }
            return (x, y)
        }
        var deg = [Int](repeating: 0, count: order.count)
        for (a, b) in e { deg[a] += 1; deg[b] += 1 }
        return LinkGraph(nodes: order.map { nodes[$0] }, titles: order.map { titles[$0] }, edges: e, degree: deg)
    }

    /// Force-directed layout: springs on links, short-range repulsion via a grid, gentle gravity.
    func layout(iterations: Int = 300) -> [CGPoint] {
        let n = nodes.count
        guard n > 0 else { return [] }
        var p = (0..<n).map { i -> CGPoint in
            // Deterministic spiral start, so the same vault always looks the same.
            let a = Double(i) * 2.399963
            let r = 12 * sqrt(Double(i) + 1)
            return CGPoint(x: r * cos(a), y: r * sin(a))
        }
        var v = [CGPoint](repeating: .zero, count: n)
        let ideal: CGFloat = 46
        let cell: CGFloat = ideal * 2.5
        for step in 0..<iterations {
            let cool = 1 - CGFloat(step) / CGFloat(iterations)
            var grid: [Int: [Int]] = [:]
            func key(_ q: CGPoint) -> Int { Int((q.x / cell).rounded(.down)) &* 73856093 ^ Int((q.y / cell).rounded(.down)) &* 19349663 }
            for i in 0..<n { grid[key(p[i]), default: []].append(i) }
            var f = [CGPoint](repeating: .zero, count: n)
            for i in 0..<n {
                let cx = Int((p[i].x / cell).rounded(.down)), cy = Int((p[i].y / cell).rounded(.down))
                for dx in -1...1 { for dy in -1...1 {
                    guard let bucket = grid[(cx + dx) &* 73856093 ^ (cy + dy) &* 19349663] else { continue }
                    for j in bucket where j != i {
                        var d = CGPoint(x: p[i].x - p[j].x, y: p[i].y - p[j].y)
                        var dist2 = d.x * d.x + d.y * d.y
                        if dist2 < 0.01 { d = CGPoint(x: CGFloat(i - j) * 0.1, y: 0.1); dist2 = 0.02 }
                        guard dist2 < cell * cell else { continue }
                        let s = ideal * ideal / dist2
                        f[i].x += d.x * s; f[i].y += d.y * s
                    }
                }}
            }
            for (a, b) in edges {
                let d = CGPoint(x: p[b].x - p[a].x, y: p[b].y - p[a].y)
                let dist = max(0.1, sqrt(d.x * d.x + d.y * d.y))
                let s = (dist - ideal) / dist * 0.08
                f[a].x += d.x * s; f[a].y += d.y * s
                f[b].x -= d.x * s; f[b].y -= d.y * s
            }
            for i in 0..<n {
                f[i].x -= p[i].x * 0.006; f[i].y -= p[i].y * 0.006   // gravity toward the centre
                v[i].x = (v[i].x + f[i].x) * 0.55; v[i].y = (v[i].y + f[i].y) * 0.55
                let speed = sqrt(v[i].x * v[i].x + v[i].y * v[i].y)
                let cap = 30 * cool + 1
                if speed > cap { v[i].x *= cap / speed; v[i].y *= cap / speed }
                p[i].x += v[i].x; p[i].y += v[i].y
            }
        }
        return p
    }
}

final class GraphView: NSView {
    var graph = LinkGraph(nodes: [], titles: [], edges: [], degree: [])
    var points: [CGPoint] = []
    var current: URL?
    var onOpen: ((URL) -> Void)?

    private var scale: CGFloat = 1
    private var offset = CGPoint.zero
    private var hover: Int?
    private var neighbors: [[Int]] = []
    private var dragStart: NSPoint?
    private var dragged = false

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    func set(_ g: LinkGraph, _ pts: [CGPoint]) {
        graph = g
        points = pts
        neighbors = [[Int]](repeating: [], count: g.nodes.count)
        for (a, b) in g.edges { neighbors[a].append(b); neighbors[b].append(a) }
        fit()
        needsDisplay = true
    }

    private func fit() {
        guard !points.isEmpty, bounds.width > 0 else { return }
        let xs = points.map(\.x), ys = points.map(\.y)
        let w = max(1, xs.max()! - xs.min()!), h = max(1, ys.max()! - ys.min()!)
        // Leave room for the scope toggle at the top and labels at the bottom.
        scale = min(2, min((bounds.width - 100) / w, (bounds.height - 150) / h))
        offset = CGPoint(x: bounds.midX - (xs.min()! + w / 2) * scale, y: bounds.midY + 15 - (ys.min()! + h / 2) * scale)
    }

    override func setFrameSize(_ newSize: NSSize) {
        let first = bounds.width == 0
        super.setFrameSize(newSize)
        if first { fit() }
    }

    private func screen(_ i: Int) -> CGPoint {
        CGPoint(x: points[i].x * scale + offset.x, y: points[i].y * scale + offset.y)
    }

    private func radius(_ i: Int) -> CGFloat { min(9, 2.5 + sqrt(CGFloat(graph.degree[i])) * 1.4) * max(0.6, min(1.6, scale)) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        dirtyRect.fill()
        guard !points.isEmpty else { return }
        let lit: Set<Int> = hover.map { Set([$0] + neighbors[$0]) } ?? []
        let edges = NSBezierPath()
        let hot = NSBezierPath()
        for (a, b) in graph.edges {
            let path = hover != nil && (a == hover || b == hover) ? hot : edges
            path.move(to: screen(a)); path.line(to: screen(b))
        }
        NSColor.labelColor.withAlphaComponent(hover == nil ? 0.13 : 0.06).setStroke()
        edges.lineWidth = 1
        edges.stroke()
        NSColor.controlAccentColor.withAlphaComponent(0.7).setStroke()
        hot.lineWidth = 1.5
        hot.stroke()

        let labelFont = NSFont.systemFont(ofSize: 11)
        for i in 0..<points.count {
            let c = screen(i)
            let r = radius(i)
            guard dirtyRect.insetBy(dx: -120, dy: -20).contains(c) else { continue }
            let isCurrent = graph.nodes[i].path == current?.path
            let dim = hover != nil && !lit.contains(i)
            let color: NSColor = isCurrent || i == hover ? .controlAccentColor
                : NSColor.secondaryLabelColor.withAlphaComponent(dim ? 0.25 : 0.85)
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)).fill()
            // Labels for the note under the mouse, its neighbours, the current note, and anything when zoomed in.
            if scale > 1.1 || lit.contains(i) || isCurrent || graph.degree[i] >= 8 {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: labelFont,
                    .foregroundColor: dim ? NSColor.tertiaryLabelColor : (i == hover || isCurrent ? NSColor.labelColor : NSColor.secondaryLabelColor),
                ]
                let s = graph.titles[i] as NSString
                let size = s.size(withAttributes: attrs)
                s.draw(at: NSPoint(x: c.x - size.width / 2, y: c.y + r + 3), withAttributes: attrs)
            }
        }
    }

    private func node(at p: NSPoint) -> Int? {
        var best: (Int, CGFloat)?
        for i in 0..<points.count {
            let c = screen(i)
            let d = hypot(c.x - p.x, c.y - p.y)
            if d < max(8, radius(i) + 4), d < (best?.1 ?? .infinity) { best = (i, d) }
        }
        return best?.0
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with e: NSEvent) {
        let h = node(at: convert(e.locationInWindow, from: nil))
        if h != hover { hover = h; needsDisplay = true }
        (h != nil ? NSCursor.pointingHand : NSCursor.arrow).set()
    }

    override func mouseDown(with e: NSEvent) { dragStart = convert(e.locationInWindow, from: nil); dragged = false }

    override func mouseDragged(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        guard let s = dragStart else { return }
        offset.x += p.x - s.x; offset.y += p.y - s.y
        dragStart = p
        dragged = true
        needsDisplay = true
    }

    override func mouseUp(with e: NSEvent) {
        defer { dragStart = nil }
        guard !dragged, let i = node(at: convert(e.locationInWindow, from: nil)) else { return }
        onOpen?(graph.nodes[i])
    }

    override func scrollWheel(with e: NSEvent) {
        if e.hasPreciseScrollingDeltas && !e.modifierFlags.contains(.command) {
            offset.x += e.scrollingDeltaX; offset.y += e.scrollingDeltaY
            needsDisplay = true
        } else {
            zoom(by: 1 + e.scrollingDeltaY * 0.01, at: convert(e.locationInWindow, from: nil))
        }
    }

    override func magnify(with e: NSEvent) { zoom(by: 1 + e.magnification, at: convert(e.locationInWindow, from: nil)) }

    private func zoom(by f: CGFloat, at p: NSPoint) {
        let new = min(8, max(0.05, scale * f))
        let k = new / scale
        offset.x = p.x - (p.x - offset.x) * k
        offset.y = p.y - (p.y - offset.y) * k
        scale = new
        needsDisplay = true
    }
}

/// View ▸ Graph (⇧⌘G): a window with the whole vault's graph, or just the current note's neighbourhood.
final class GraphWindowController: NSWindowController {
    private let view = GraphView()
    private let localToggle = NSSegmentedControl(labels: ["Local", "All notes"], trackingMode: .selectOne, target: nil, action: nil)
    private let status = NSTextField(labelWithString: "")
    private weak var controller: MainWindowController?
    private var full: LinkGraph?

    init(controller: MainWindowController) {
        self.controller = controller
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 620),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                         backing: .buffered, defer: true)
        w.title = "Graph"
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.setFrameAutosaveName("WriterGraph")
        super.init(window: w)
        view.onOpen = { [weak controller] u in controller?.open(u); controller?.window?.makeKeyAndOrderFront(nil) }
        localToggle.target = self
        localToggle.action = #selector(scopeChanged)
        localToggle.selectedSegment = UserDefaults.standard.bool(forKey: "graphAll") ? 1 : 0
        status.textColor = .tertiaryLabelColor
        status.font = .systemFont(ofSize: 11)
        let root = NSView()
        for v in [view, localToggle, status] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: root.topAnchor),
            view.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            localToggle.topAnchor.constraint(equalTo: root.topAnchor, constant: 36),
            localToggle.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            status.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -10),
            status.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
        ])
        w.contentView = root
    }
    required init?(coder: NSCoder) { fatalError() }

    func present() {
        if window?.isVisible != true { window?.center() }
        showWindow(nil)
        refresh()
    }

    @objc private func scopeChanged() {
        UserDefaults.standard.set(localToggle.selectedSegment == 1, forKey: "graphAll")
        refresh(rebuild: false)
    }

    func refresh(rebuild: Bool = true) {
        guard let c = controller else { return }
        view.current = c.editor.url
        status.stringValue = "Building graph…"
        let show: (LinkGraph) -> Void = { [weak self] g in
            guard let self else { return }
            var shown = g
            if self.localToggle.selectedSegment == 0 {
                if let cur = c.editor.url, let i = g.nodes.firstIndex(where: { $0.path == cur.path }) {
                    shown = g.local(around: i)
                }
            }
            let sub = shown
            DispatchQueue.global(qos: .userInitiated).async {
                let pts = sub.layout(iterations: sub.nodes.count > 3000 ? 160 : 300)
                DispatchQueue.main.async {
                    self.view.set(sub, pts)
                    self.status.stringValue = "\(sub.nodes.count) notes · \(sub.edges.count) links"
                }
            }
        }
        if !rebuild, let full { show(full); return }
        LinkGraph.build(c.vault) { [weak self] g in
            self?.full = g
            show(g)
        }
    }
}
