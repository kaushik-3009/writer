import AppKit

/// The right-hand panel: Backlinks, Outline and Graph for the note you're in, one at a time.
final class InspectorViewController: NSViewController {
    enum Pane: Int, CaseIterable {
        case backlinks, outline, graph
        var title: String { ["Backlinks", "Outline", "Graph"][rawValue] }
        var symbol: String { ["link", "list.bullet.indent", "point.3.connected.trianglepath.dotted"][rawValue] }
    }

    let backlinks = BacklinksViewController()
    let outline = OutlinePanel()
    let graph = GraphPanel()
    private let tabs = NSStackView()
    private var buttons: [NSButton] = []
    private let container = NSView()
    var onChange: ((Pane) -> Void)?

    private(set) var pane: Pane = Pane(rawValue: UserDefaults.standard.integer(forKey: "inspectorPane")) ?? .backlinks

    override func loadView() {
        let v = SurfaceView(Palette.panel)
        v.onAppearance = { [weak self] in self?.styleButtons() }

        tabs.orientation = .horizontal
        tabs.spacing = 2
        tabs.distribution = .fillEqually
        for p in Pane.allCases {
            let b = NSButton(title: p.title, target: self, action: #selector(pick(_:)))
            b.tag = p.rawValue
            b.isBordered = false
            b.font = .systemFont(ofSize: 11.5, weight: .medium)
            b.image = NSImage(systemSymbolName: p.symbol, accessibilityDescription: p.title)?
                .withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
            b.imagePosition = .imageLeading
            b.imageHugsTitle = true
            b.wantsLayer = true
            b.layer?.cornerRadius = 6
            b.toolTip = p.title
            buttons.append(b)
            tabs.addArrangedSubview(b)
        }
        let rule = NSBox()
        rule.boxType = .separator
        for s in [tabs, rule, container] as [NSView] {
            s.translatesAutoresizingMaskIntoConstraints = false
            v.addSubview(s)
        }
        NSLayoutConstraint.activate([
            tabs.topAnchor.constraint(equalTo: v.safeAreaLayoutGuide.topAnchor, constant: 8),
            tabs.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 8),
            tabs.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -8),
            tabs.heightAnchor.constraint(equalToConstant: 26),
            rule.topAnchor.constraint(equalTo: tabs.bottomAnchor, constant: 8),
            rule.leadingAnchor.constraint(equalTo: v.leadingAnchor),
            rule.trailingAnchor.constraint(equalTo: v.trailingAnchor),
            container.topAnchor.constraint(equalTo: rule.bottomAnchor),
            container.leadingAnchor.constraint(equalTo: v.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: v.trailingAnchor),
            container.bottomAnchor.constraint(equalTo: v.bottomAnchor),
        ])
        view = v
        for c in [backlinks, outline, graph] as [NSViewController] { addChild(c) }
        show(pane)
    }

    @objc private func pick(_ sender: NSButton) {
        guard let p = Pane(rawValue: sender.tag) else { return }
        show(p)
    }

    func show(_ p: Pane) {
        pane = p
        UserDefaults.standard.set(p.rawValue, forKey: "inspectorPane")
        container.subviews.forEach { $0.removeFromSuperview() }
        let child = [backlinks, outline, graph][p.rawValue] as NSViewController
        let cv = child.view
        cv.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(cv)
        NSLayoutConstraint.activate([
            cv.topAnchor.constraint(equalTo: container.topAnchor),
            cv.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            cv.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            cv.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
        styleButtons()
        onChange?(p)
    }

    private func styleButtons() {
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
        for b in buttons {
            let on = b.tag == pane.rawValue
            b.contentTintColor = on ? .labelColor : .secondaryLabelColor
            b.layer?.backgroundColor = on ? Palette.selection.cgColor : NSColor.clear.cgColor
            b.attributedTitle = NSAttributedString(string: b.title, attributes: [
                .font: NSFont.systemFont(ofSize: 11.5, weight: on ? .semibold : .medium),
                .foregroundColor: on ? NSColor.labelColor : NSColor.secondaryLabelColor,
            ])
        }
        }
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
    private let scope = NSSegmentedControl(labels: ["Local", "All notes"], trackingMode: .selectOne, target: nil, action: nil)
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

/// Writer's own surface colours, so the window reads as one tool rather than stock panels.
enum Palette {
    static func dyn(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { app in
            let hex = app.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
    }
    /// The writing surface.
    static let editor = dyn(0xFFFFFF, 0x18191D)
    /// Sidebar, tab strip, status bar and side panel.
    static let chrome = dyn(0xF5F5F7, 0x1F2025)
    static let panel = chrome
    /// Hairlines between areas.
    static let border = dyn(0xE3E3E8, 0x2C2D33)
    /// Selected rows and the active tab marker.
    static let selection = NSColor(name: nil) { app in
        app.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.06)
    }
}

/// A plain view filled with a (dynamic) colour that follows light and dark mode.
final class SurfaceView: NSView {
    var color: NSColor { didSet { needsDisplay = true } }
    var onAppearance: (() -> Void)?
    init(_ color: NSColor) {
        self.color = color
        super.init(frame: .zero)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = color.cgColor }
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        onAppearance?()
    }
}
