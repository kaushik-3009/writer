import AppKit

private final class SwitcherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// A rounded accent highlight for the chosen row.
private final class EmphasizedRowView: NSTableRowView {
    override var isEmphasized: Bool { get { true } set {} }
    override func drawSelection(in dirtyRect: NSRect) {
        Palette.accent.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 8, dy: 1), xRadius: 8, yRadius: 8).fill()
    }
}

/// A palette row: a title, a quieter line under it, and a shortcut on the right.
private final class PaletteCell: NSTableCellView {
    let title = NSTextField(labelWithString: "")
    let detail = NSTextField(labelWithString: "")
    let key = NSTextField(labelWithString: "")

    init(id: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        identifier = id
        title.font = .systemFont(ofSize: 13.5, weight: .medium)
        detail.font = .systemFont(ofSize: 11.5)
        key.font = .systemFont(ofSize: 12, weight: .medium)
        for f in [title, detail] {
            f.lineBreakMode = .byTruncatingTail
            f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        key.setContentCompressionResistancePriority(.required, for: .horizontal)
        key.alignment = .right
        textField = title
        let text = NSStackView(views: [title, detail])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 1
        for v in [text, key] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            text.centerYAnchor.constraint(equalTo: centerYAnchor),
            text.trailingAnchor.constraint(lessThanOrEqualTo: key.leadingAnchor, constant: -12),
            key.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            key.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        recolor()
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ t: String, _ d: String, _ k: String) {
        title.stringValue = t
        detail.stringValue = d
        detail.isHidden = d.isEmpty
        key.stringValue = k
    }

    override var backgroundStyle: NSView.BackgroundStyle { didSet { recolor() } }
    private func recolor() {
        let on = backgroundStyle == .emphasized
        title.textColor = on ? .white : .labelColor
        detail.textColor = on ? NSColor.white.withAlphaComponent(0.78) : .secondaryLabelColor
        key.textColor = on ? NSColor.white.withAlphaComponent(0.85) : .tertiaryLabelColor
    }
}

enum Fuzzy {
    private static func isSeparator(_ c: UInt16) -> Bool { c == 47 || c == 32 || c == 45 || c == 95 || c == 46 } // / space - _ .

    /// Greedy subsequence match. Rewards consecutive runs, word starts and matches in the file name.
    static func score(_ q: [UInt16], _ t: [UInt16], nameStart: Int) -> Int? {
        guard !q.isEmpty else { return 0 }
        var qi = 0, score = 0, last = -2
        for i in 0..<t.count where qi < q.count {
            guard t[i] == q[qi] else { continue }
            var s = 1
            if i == last + 1 { s += 5 }
            if i == 0 || isSeparator(t[i - 1]) { s += 8 }
            if i >= nameStart { s += 3 }
            score += s
            last = i
            qi += 1
        }
        return qi == q.count ? score * 4 - t.count : nil
    }
}

/// ⌘O: fuzzy-find (or create) a note.  ⇧⌘F: full-text search across the vault.
/// ⇧⌘J: jump to a heading in this note.  ⇧⌘P: run any menu command.
final class QuickSwitcher: NSObject, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    enum Mode { case files, content, headings, commands }

    private struct Row {
        var url: URL?
        var title: String
        var detail: String
        var key: String = ""
        var range: NSRange? = nil
        var create: String? = nil
        var run: (() -> Void)? = nil
    }
    /// A searchable item for the headings and commands modes.
    private struct Item {
        let title: String
        let detail: String
        var key: String = ""
        let lower: [UInt16]
        let run: () -> Void
    }
    private var items: [Item] = []
    private struct Entry {
        let url: URL
        let title: String
        let folder: String
        let lower: [UInt16]
        let nameStart: Int
    }

    private unowned let controller: MainWindowController
    private let panel: SwitcherPanel
    private let field = NSTextField()
    private let table = NSTableView()
    private var rows: [Row] = []
    private var entries: [Entry] = []
    private var mode: Mode = .files
    private var pending: DispatchWorkItem?

    init(controller: MainWindowController) {
        self.controller = controller
        panel = SwitcherPanel(contentRect: NSRect(x: 0, y: 0, width: 620, height: 420),
                              styleMask: [.borderless], backing: .buffered, defer: true)
        super.init()
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.delegate = self

        let fx = NSVisualEffectView()
        fx.material = .popover
        fx.state = .active
        fx.blendingMode = .behindWindow
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 12
        fx.layer?.masksToBounds = true
        panel.contentView = fx

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 19, weight: .regular)
        field.delegate = self
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true

        let sep = NSBox()
        sep.boxType = .separator

        let col = NSTableColumn(identifier: .init("c"))
        table.addTableColumn(col)
        table.headerView = nil
        table.style = .inset
        table.rowHeight = 44
        table.intercellSpacing = NSSize(width: 0, height: 2)
        table.backgroundColor = .clear
        table.refusesFirstResponder = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(commitClick)

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true

        for v in [field, sep, scroll] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            fx.addSubview(v)
        }
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: fx.topAnchor, constant: 14),
            field.leadingAnchor.constraint(equalTo: fx.leadingAnchor, constant: 18),
            field.trailingAnchor.constraint(equalTo: fx.trailingAnchor, constant: -18),
            sep.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 12),
            sep.leadingAnchor.constraint(equalTo: fx.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: fx.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: sep.bottomAnchor, constant: 4),
            scroll.leadingAnchor.constraint(equalTo: fx.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: fx.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: fx.bottomAnchor, constant: -6),
        ])
    }

    func show(_ mode: Mode, query: String? = nil) {
        self.mode = mode
        switch mode {
        case .files: field.placeholderString = "Find or create a note…"; buildEntries()
        case .content: field.placeholderString = "Search all notes…"
        case .headings: field.placeholderString = "Jump to heading…"; buildHeadings()
        case .commands: field.placeholderString = "Run a command…"; buildCommands()
        }
        if let query { field.stringValue = query }
        if let w = controller.window {
            let f = w.frame
            let size = NSSize(width: min(620, f.width - 60), height: min(420, f.height - 80))
            panel.setFrame(NSRect(x: f.midX - size.width / 2, y: f.maxY - size.height - min(120, f.height * 0.15),
                                  width: size.width, height: size.height), display: false)
        }
        refresh()
        let wasVisible = panel.isVisible
        if !wasVisible && !Motion.reduced {
            let end = panel.frame
            panel.alphaValue = 0
            panel.setFrame(end.offsetBy(dx: 0, dy: 8), display: false)
            panel.makeKeyAndOrderFront(nil)
            Motion.animate(Motion.normal) {
                panel.animator().alphaValue = 1
                panel.animator().setFrame(end, display: true)
            }
        } else {
            panel.alphaValue = 1
            panel.makeKeyAndOrderFront(nil)
        }
        panel.makeFirstResponder(field)
        if query == nil { field.currentEditor()?.selectAll(nil) }
        else { field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0) }
    }

    private func buildHeadings() {
        let ed = controller.editor
        let ns = ed.storage.string as NSString
        let rx = MarkdownHighlighter.heading
        var out: [Item] = []
        let fences = ed.highlighter.fences
        rx.enumerateMatches(in: ns as String, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
            guard let m, !fences.contains(where: { NSLocationInRange(m.range.location, $0) }) else { return }
            let level = m.range(at: 2).length
            let text = ns.substring(from: NSMaxRange(m.range(at: 1))).components(separatedBy: "\n")[0]
            let range = m.range
            let indent = String(repeating: "    ", count: level - 1)
            out.append(Item(title: indent + text, detail: "", key: "H\(level)", lower: Array(text.lowercased().utf16)) { [weak ed] in
                ed?.reveal(range)
            })
        }
        items = out
    }

    private func buildCommands() {
        var out: [Item] = []
        func walk(_ menu: NSMenu, _ path: [String]) {
            for item in menu.items where !item.isSeparatorItem && !item.isHidden {
                if let sub = item.submenu {
                    if sub == NSApp.servicesMenu || item.title == "Services" { continue }
                    walk(sub, path + [item.title])
                    continue
                }
                guard let action = item.action, !path.isEmpty else { continue }
                let key = Self.shortcut(item)
                let where_ = path.joined(separator: " ▸ ")
                let target = item.target
                out.append(Item(title: item.title, detail: where_, key: key,
                                lower: Array(item.title.lowercased().utf16)) { [weak item, weak controller] in
                    guard let item else { return }
                    if NSApp.sendAction(action, to: target, from: item) { return }
                    // Not routed (the window isn't key yet): walk the main window's responder chain.
                    guard let w = controller?.window else { return }
                    var r: NSResponder? = w.firstResponder
                    while let x = r {
                        if x.responds(to: action) { x.perform(action, with: item); return }
                        r = x.nextResponder
                    }
                    if let d = w.delegate as? NSObject, d.responds(to: action) { d.perform(action, with: item) }
                })
            }
        }
        if let main = NSApp.mainMenu { walk(main, []) }
        items = out
    }

    private static func shortcut(_ item: NSMenuItem) -> String {
        guard !item.keyEquivalent.isEmpty else { return "" }
        let m = item.keyEquivalentModifierMask
        var s = ""
        if m.contains(.control) { s += "⌃" }
        if m.contains(.option) { s += "⌥" }
        if m.contains(.shift) { s += "⇧" }
        if m.contains(.command) { s += "⌘" }
        switch item.keyEquivalent {
        case "\r": s += "↩"
        case "\u{8}": s += "⌫"
        case String(UnicodeScalar(NSUpArrowFunctionKey)!): s += "↑"
        case String(UnicodeScalar(NSDownArrowFunctionKey)!): s += "↓"
        default: s += item.keyEquivalent.uppercased()
        }
        return s
    }

    /// Titles currently listed (for tests).
    var listedTitles: [String] { rows.map(\.title) }

    /// Runs the listed row at `index` (for tests).
    func choose(_ index: Int) { commit(index) }

    /// Called after the switcher closes (after any chosen note has opened).
    var onDismiss: (() -> Void)?

    private func close() {
        pending?.cancel()
        let wasOpen = panel.isVisible
        panel.orderOut(nil)
        if wasOpen { DispatchQueue.main.async { [weak self] in self?.onDismiss?() } }
    }

    func windowDidResignKey(_ notification: Notification) { close() }

    // MARK: Results

    private func buildEntries() {
        let v = controller.vault
        entries = v.files.map { u in
            let rel = (v.relativePath(u) as NSString).deletingPathExtension
            let lower = Array(rel.lowercased().utf16)
            let slash = rel.utf16.lastIndex(of: 47).map { rel.utf16.distance(from: rel.utf16.startIndex, to: $0) + 1 } ?? 0
            let folder = (rel as NSString).deletingLastPathComponent
            return Entry(url: u, title: v.title(u), folder: folder, lower: lower, nameStart: slash)
        }
    }

    private func row(_ e: Entry) -> Row { Row(url: e.url, title: e.title, detail: e.folder) }

    private func refresh() {
        let q = field.stringValue.trimmingCharacters(in: .whitespaces)
        switch mode {
        case .files:
            if q.isEmpty {
                let byPath = Dictionary(entries.map { ($0.url.path, $0) }, uniquingKeysWith: { a, _ in a })
                let recent = controller.recent.compactMap { byPath[$0.path] }
                let seen = Set(recent.map(\.url.path))
                rows = (recent + entries.filter { !seen.contains($0.url.path) }).prefix(100).map(row)
            } else {
                let ql = Array(q.lowercased().utf16).filter { $0 != 32 }
                var scored: [(Int, Int)] = []
                for (i, e) in entries.enumerated() {
                    if let s = Fuzzy.score(ql, e.lower, nameStart: e.nameStart) { scored.append((s, i)) }
                }
                scored.sort { $0.0 > $1.0 }
                rows = scored.prefix(100).map { row(entries[$0.1]) }
                let lq = q.lowercased()
                let exists = entries.contains { $0.title.lowercased() == lq || String(decoding: $0.lower, as: UTF16.self) == lq }
                if !exists { rows.append(Row(url: nil, title: "Create “\(q)”", detail: "New note", key: "↩", create: q)) }
            }
            reloadTable()
        case .headings, .commands:
            if q.isEmpty {
                rows = items.map { i in Row(url: nil, title: i.title, detail: i.detail, key: i.key, run: i.run) }
            } else {
                let ql = Array(q.lowercased().utf16).filter { $0 != 32 }
                var scored: [(Int, Int)] = []
                for (n, i) in items.enumerated() {
                    if let s = Fuzzy.score(ql, i.lower, nameStart: 0) { scored.append((s, n)) }
                }
                scored.sort { $0.0 > $1.0 }
                rows = scored.map { items[$0.1] }.map { i in
                    Row(url: nil, title: i.title.trimmingCharacters(in: .whitespaces), detail: i.detail, key: i.key, run: i.run)
                }
            }
            reloadTable()
        case .content:
            pending?.cancel()
            guard q.count >= 2 else { rows = []; reloadTable(); return }
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.controller.vault.search(q) { [weak self] matches in
                    guard let self else { return }
                    self.rows = matches.map { Row(url: $0.url, title: $0.url.deletingPathExtension().lastPathComponent,
                                                  detail: $0.snippet, range: $0.range) }
                    self.reloadTable()
                }
            }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
        }
    }

    private func reloadTable() {
        table.reloadData()
        if !rows.isEmpty {
            table.selectRowIndexes([0], byExtendingSelection: false)
            table.scrollRowToVisible(0)
        }
    }

    private func move(_ d: Int) {
        guard !rows.isEmpty else { return }
        let i = max(0, min(rows.count - 1, table.selectedRow + d))
        table.selectRowIndexes([i], byExtendingSelection: false)
        table.scrollRowToVisible(i)
    }

    private func commit(_ index: Int) {
        guard rows.indices.contains(index) else { return }
        let r = rows[index]
        close()
        if let run = r.run {
            controller.window?.makeKeyAndOrderFront(nil)
            DispatchQueue.main.async { run() }
        } else if let name = r.create {
            controller.createAndOpen(name, in: controller.vault.root)
        } else if let u = r.url {
            controller.open(u, reveal: r.range)
        }
    }

    @objc private func commitClick() { commit(table.clickedRow) }

    // MARK: Delegates

    func controlTextDidChange(_ obj: Notification) { refresh() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        switch sel {
        case #selector(NSResponder.moveUp(_:)): move(-1)
        case #selector(NSResponder.moveDown(_:)): move(1)
        case #selector(NSResponder.insertNewline(_:)): commit(table.selectedRow)
        case #selector(NSResponder.cancelOperation(_:)): close()
        default: return false
        }
        return true
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { EmphasizedRowView() }

    func tableView(_ tv: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("sw")
        let cell = (tv.makeView(withIdentifier: id, owner: self) as? PaletteCell) ?? PaletteCell(id: id)
        let r = rows[row]
        cell.set(r.title, r.detail, r.key)
        return cell
    }
}
