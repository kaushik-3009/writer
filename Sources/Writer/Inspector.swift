import AppKit

/// The right-hand panel: Backlinks, Outline and Graph for the note you're in, one at a time.
final class InspectorViewController: NSViewController {
    enum Pane: Int, CaseIterable {
        case backlinks, outline, graph, properties
        var title: String { ["Backlinks", "Outline", "Graph", "Properties"][rawValue] }
        var symbol: String { ["link", "list.bullet.indent", "point.3.connected.trianglepath.dotted", "slider.horizontal.3"][rawValue] }
        var shortcut: String { ["⇧⌘B", "⌥⌘O", "⇧⌘G", "⌥⌘I"][rawValue] }
        /// Left to right in the panel's switcher.
        static let order: [Pane] = [.properties, .backlinks, .outline, .graph]
    }

    let backlinks = BacklinksViewController()
    let outline = OutlinePanel()
    let graph = GraphPanel()
    let properties = PropertiesPanel()
    private let tabs = NSStackView()
    /// The pane switcher. The window puts it in the title bar, above the panel, in line with the tabs.
    let switcher = SwitcherTrack()
    /// Keeps the switcher as wide as the panel under it.
    private lazy var switcherWidth = switcher.widthAnchor.constraint(equalToConstant: 216)

    override func viewDidLayout() {
        super.viewDidLayout()
        let w = max(150, view.bounds.width - 24)
        if abs(switcherWidth.constant - w) > 0.5 { switcherWidth.constant = w }
    }
    private var buttons: [HoverButton] = []
    /// The raised pill behind the chosen tab; it slides when you switch.
    private let thumb = NSView()
    private var shownOnce = false
    private let container = NSView()
    private let paneTitle = NSTextField(labelWithString: "")
    private var panes: [NSViewController] { [backlinks, outline, graph, properties] }
    var onChange: ((Pane) -> Void)?

    private(set) var pane: Pane = Pane(rawValue: UserDefaults.standard.integer(forKey: "inspectorPane")) ?? .backlinks

    override func loadView() {
        let v = SurfaceView(Palette.panel, blurs: true)
        v.onAppearance = { [weak self] in self?.styleButtons() }

        // A segmented track of roomy icon buttons (shown in the title bar), then the pane's name as a section header.
        let track = switcher
        track.onLayout = { [weak self] in self?.placeThumb(animated: false) }
        tabs.orientation = .horizontal
        tabs.spacing = 2
        tabs.distribution = .fillEqually
        tabs.edgeInsets = NSEdgeInsets(top: 3, left: 3, bottom: 3, right: 3)
        thumb.wantsLayer = true
        thumb.layer?.cornerRadius = 6
        thumb.layer?.shadowOffset = CGSize(width: 0, height: -1)
        thumb.layer?.shadowRadius = 2
        track.addSubview(thumb)
        for p in Pane.order {
            let b = HoverButton(p.symbol, p.title + (p.shortcut.isEmpty ? "" : "  " + p.shortcut), size: 14,
                                target: self, action: #selector(pick(_:)))
            b.tag = p.rawValue
            b.radius = 6
            b.heightAnchor.constraint(equalToConstant: 28).isActive = true
            buttons.append(b)
            tabs.addArrangedSubview(b)
        }
        paneTitle.font = .systemFont(ofSize: 11, weight: .semibold)
        paneTitle.textColor = .secondaryLabelColor
        tabs.translatesAutoresizingMaskIntoConstraints = false
        track.addSubview(tabs)
        for s in [paneTitle, container] as [NSView] {
            s.translatesAutoresizingMaskIntoConstraints = false
            v.addSubview(s)
        }
        NSLayoutConstraint.activate([
            switcherWidth,
            track.heightAnchor.constraint(equalToConstant: 34),
            tabs.topAnchor.constraint(equalTo: track.topAnchor),
            tabs.bottomAnchor.constraint(equalTo: track.bottomAnchor),
            tabs.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            tabs.trailingAnchor.constraint(equalTo: track.trailingAnchor),
            paneTitle.topAnchor.constraint(equalTo: v.safeAreaLayoutGuide.topAnchor, constant: 16),
            paneTitle.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 16),
            paneTitle.trailingAnchor.constraint(lessThanOrEqualTo: v.trailingAnchor, constant: -16),
            container.topAnchor.constraint(equalTo: paneTitle.bottomAnchor, constant: 6),
            container.leadingAnchor.constraint(equalTo: v.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: v.trailingAnchor),
            container.bottomAnchor.constraint(equalTo: v.bottomAnchor),
        ])
        view = v
        for c in panes { addChild(c) }
        show(pane)
    }

    private func placeThumb(animated: Bool) {
        guard let b = buttons.first(where: { $0.tag == pane.rawValue }), b.frame.width > 0 else { return }
        let target = b.frame
        if animated && shownOnce && thumb.frame.width > 0 {
            Motion.animate(Motion.normal) { thumb.animator().frame = target }
        } else {
            thumb.frame = target
        }
        shownOnce = true
    }

    @objc private func pick(_ sender: NSButton) {
        guard let p = Pane(rawValue: sender.tag) else { return }
        show(p)
    }

    func show(_ p: Pane) {
        pane = p
        UserDefaults.standard.set(p.rawValue, forKey: "inspectorPane")
        container.subviews.forEach { $0.removeFromSuperview() }
        let child = panes[p.rawValue]
        let cv = child.view
        let animate = isViewLoaded && view.window != nil && switcher.window != nil
        cv.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(cv)
        NSLayoutConstraint.activate([
            cv.topAnchor.constraint(equalTo: container.topAnchor),
            cv.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            cv.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            cv.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
        if animate {
            cv.alphaValue = 0
            Motion.animate(Motion.normal) { cv.animator().alphaValue = 1 }
        } else {
            cv.alphaValue = 1
        }
        styleButtons()
        placeThumb(animated: animate)
        onChange?(p)
    }

    private func styleButtons() {
        paneTitle.stringValue = pane.title.uppercased()
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            for b in buttons { b.isOn = b.tag == pane.rawValue }
            let dark = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            thumb.layer?.backgroundColor = (dark ? NSColor.white.withAlphaComponent(0.13) : NSColor.white).cgColor
            thumb.layer?.shadowOpacity = dark ? 0 : 0.14
        }
    }
}

/// The rounded track behind the side panel's pane buttons.
final class SwitcherTrack: NSView {
    var onLayout: (() -> Void)?
    override func layout() { super.layout(); onLayout?() }
    override var mouseDownCanMoveWindow: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        Palette.selection.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 9, yRadius: 9).fill()
    }
}

/// The headings of the current note; click one to jump there. The current section is highlighted.
final class OutlinePanel: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    struct Heading { let level: Int; let title: String; let range: NSRange }
    private(set) var headings: [Heading] = []
    private let table = NSTableView()
    private let empty = NSTextField(wrappingLabelWithString: "No headings in this note.")
    var onJump: ((NSRange) -> Void)?

    override func loadView() {
        let v = NSView()
        let col = NSTableColumn(identifier: .init("h"))
        table.addTableColumn(col)
        table.headerView = nil
        table.style = .plain
        table.rowHeight = 24
        table.backgroundColor = .clear
        table.intercellSpacing = NSSize(width: 0, height: 2)
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        let sv = NSScrollView()
        sv.documentView = table
        sv.drawsBackground = false
        sv.hasVerticalScroller = true
        sv.autohidesScrollers = true
        empty.font = .systemFont(ofSize: 12)
        empty.textColor = .tertiaryLabelColor
        for s in [sv, empty] as [NSView] { s.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(s) }
        NSLayoutConstraint.activate([
            sv.topAnchor.constraint(equalTo: v.topAnchor, constant: 6),
            sv.bottomAnchor.constraint(equalTo: v.bottomAnchor),
            sv.leadingAnchor.constraint(equalTo: v.leadingAnchor),
            sv.trailingAnchor.constraint(equalTo: v.trailingAnchor),
            empty.topAnchor.constraint(equalTo: v.topAnchor, constant: 14),
            empty.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 16),
            empty.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -16),
        ])
        view = v
    }

    /// Rebuilds from the note text, skipping headings inside code fences.
    func update(_ text: NSString, fences: [NSRange]) {
        var out: [Heading] = []
        MarkdownHighlighter.heading.enumerateMatches(in: text as String, range: NSRange(location: 0, length: text.length)) { m, _, _ in
            guard let m, !fences.contains(where: { NSLocationInRange(m.range.location, $0) }) else { return }
            let level = m.range(at: 2).length
            let title = text.substring(from: NSMaxRange(m.range(at: 1))).components(separatedBy: "\n")[0]
                .trimmingCharacters(in: CharacterSet(charactersIn: "# \t"))
            out.append(Heading(level: level, title: title, range: m.range))
        }
        headings = out
        _ = view
        empty.isHidden = !out.isEmpty
        table.reloadData()
    }

    /// Marks the heading whose section contains `location`.
    func highlight(at location: Int) {
        guard isViewLoaded else { return }
        let i = headings.lastIndex { $0.range.location <= location }
        if let i { table.selectRowIndexes([i], byExtendingSelection: false) } else { table.deselectAll(nil) }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { headings.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let h = headings[row]
        let cell = NSTableCellView()
        let label = NSTextField(labelWithString: h.title.isEmpty ? "Untitled" : h.title)
        label.font = .systemFont(ofSize: 12.5, weight: h.level == 1 ? .semibold : h.level == 2 ? .medium : .regular)
        label.textColor = h.level <= 2 ? .labelColor : .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(label)
        cell.textField = label
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 14 + CGFloat(h.level - 1) * 12),
            label.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -10),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    @objc private func clicked() {
        let r = table.clickedRow
        guard headings.indices.contains(r) else { return }
        onJump?(headings[r].range)
    }
}

/// The link graph in the side panel: the current note's neighbourhood, or the whole vault.
final class GraphPanel: NSViewController {
    let graphView = GraphView()
    // Lazy: a segmented control pulls in SwiftUI on recent macOS, which launch shouldn't pay for
    // until the graph is actually shown.
    private lazy var scope = NSSegmentedControl(labels: ["Local", "All notes"], trackingMode: .selectOne, target: nil, action: nil)
    private let status = NSTextField(labelWithString: "")
    weak var controller: MainWindowController?
    private var full: LinkGraph?
    private var fullPoints: [CGPoint]?
    private var building = false
    private var shownFor: String?

    override func loadView() {
        let v = NSView()
        scope.target = self
        scope.action = #selector(scopeChanged)
        scope.controlSize = .small
        scope.font = .systemFont(ofSize: 11)
        scope.selectedSegment = UserDefaults.standard.bool(forKey: "graphAll") ? 1 : 0
        status.textColor = .tertiaryLabelColor
        status.font = .systemFont(ofSize: 10.5)
        for s in [graphView, scope, status] as [NSView] { s.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(s) }
        NSLayoutConstraint.activate([
            graphView.topAnchor.constraint(equalTo: v.topAnchor),
            graphView.bottomAnchor.constraint(equalTo: v.bottomAnchor),
            graphView.leadingAnchor.constraint(equalTo: v.leadingAnchor),
            graphView.trailingAnchor.constraint(equalTo: v.trailingAnchor),
            scope.topAnchor.constraint(equalTo: v.topAnchor, constant: 10),
            scope.centerXAnchor.constraint(equalTo: v.centerXAnchor),
            status.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -8),
            status.centerXAnchor.constraint(equalTo: v.centerXAnchor),
        ])
        graphView.onOpen = { [weak self] u in self?.controller?.open(u) }
        view = v
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        refresh()
    }

    @objc private func scopeChanged() {
        UserDefaults.standard.set(scope.selectedSegment == 1, forKey: "graphAll")
        shownFor = nil
        refresh()
    }

    /// The vault's links changed: rebuild the next time the graph is shown.
    func invalidate() {
        full = nil
        fullPoints = nil
        shownFor = nil
        if view.window != nil { refresh() }
    }

    /// Shows the graph for the current note. Cheap when nothing changed.
    func refresh() {
        guard let c = controller, view.window != nil else { return }
        let all = scope.selectedSegment == 1
        let key = all ? "*" : (c.editor.url?.path ?? "")
        graphView.current = c.editor.url
        guard key != shownFor else { graphView.needsDisplay = true; return }
        guard let g = full else {
            guard !building else { return }
            building = true
            status.stringValue = "Building graph…"
            LinkGraph.build(c.vault) { [weak self] g in
                self?.building = false
                self?.full = g
                self?.refresh()
            }
            return
        }
        shownFor = key
        if all, let pts = fullPoints {
            graphView.set(g, pts)
            status.stringValue = "\(g.nodes.count) notes · \(g.edges.count) links"
            return
        }
        var shown = g
        if !all {
            guard let cur = c.editor.url, let i = g.nodes.firstIndex(where: { $0.path == cur.path }) else {
                graphView.set(LinkGraph(nodes: [], titles: [], edges: [], degree: []), [])
                status.stringValue = "No note open"
                return
            }
            shown = g.local(around: i)
        }
        let sub = shown
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let pts = sub.layout(iterations: sub.nodes.count > 3000 ? 160 : 300)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.shownFor == key else { return }
                if all { self.fullPoints = pts }
                self.graphView.set(sub, pts)
                self.status.stringValue = "\(sub.nodes.count) notes · \(sub.edges.count) links"
            }
        }
    }
}
