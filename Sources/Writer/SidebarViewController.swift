import AppKit

final class FileNode: NSObject {
    let url: URL
    let isDir: Bool
    var children: [FileNode] = []
    init(url: URL, isDir: Bool) { self.url = url; self.isDir = isDir }
    var name: String { isDir ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent }
}

final class SidebarViewController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate {
    weak var controller: MainWindowController?
    private let outline = NSOutlineView()
    private var root = FileNode(url: URL(fileURLWithPath: "/"), isDir: true)
    private var suppressSelection = false
    private var contextNode: FileNode?

    override func loadView() {
        let col = NSTableColumn(identifier: .init("name"))
        outline.addTableColumn(col)
        outline.outlineTableColumn = col
        outline.headerView = nil
        outline.style = .sourceList
        outline.floatsGroupRows = false
        outline.indentationPerLevel = 12
        outline.autoresizesOutlineColumn = false
        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.action = #selector(clicked)
        let menu = NSMenu()
        menu.delegate = self
        outline.menu = menu

        let scroll = NSScrollView()
        scroll.documentView = outline
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        view = scroll
    }

    // MARK: Data

    func reload() {
        guard let v = controller?.vault else { return }
        let expanded = expandedPaths(root)
        let r = FileNode(url: v.root, isDir: true)
        var map: [String: FileNode] = [v.root.path: r]
        for d in v.dirs {
            let n = FileNode(url: d, isDir: true)
            map[d.path] = n
            map[d.deletingLastPathComponent().path]?.children.append(n)
        }
        for f in v.files {
            map[f.deletingLastPathComponent().path]?.children.append(FileNode(url: f, isDir: false))
        }
        sortTree(r)
        root = r
        suppressSelection = true
        outline.reloadData()
        restoreExpanded(root, expanded)
        if let cur = controller?.editor.url { select(cur) } else { outline.deselectAll(nil) }
        suppressSelection = false
    }

    private func sortTree(_ n: FileNode) {
        n.children.sort {
            if $0.isDir != $1.isDir { return $0.isDir }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        n.children.forEach { if $0.isDir { sortTree($0) } }
    }

    private func expandedPaths(_ n: FileNode) -> Set<String> {
        var s = Set<String>()
        for c in n.children where c.isDir && outline.isItemExpanded(c) {
            s.insert(c.url.path)
            s.formUnion(expandedPaths(c))
        }
        return s
    }

    private func restoreExpanded(_ n: FileNode, _ paths: Set<String>) {
        for c in n.children where c.isDir && paths.contains(c.url.path) {
            outline.expandItem(c)
            restoreExpanded(c, paths)
        }
    }

    private func path(to url: URL, from n: FileNode) -> [FileNode]? {
        for c in n.children {
            if c.url.path == url.path { return [c] }
            if c.isDir, url.path.hasPrefix(c.url.path + "/"), let p = path(to: url, from: c) { return [c] + p }
        }
        return nil
    }

    func select(_ url: URL) {
        guard let p = path(to: url, from: root) else { outline.deselectAll(nil); return }
        p.dropLast().forEach { outline.expandItem($0) }
        let row = outline.row(forItem: p.last)
        guard row >= 0 else { return }
        let prev = suppressSelection
        suppressSelection = true
        outline.selectRowIndexes([row], byExtendingSelection: false)
        outline.scrollRowToVisible(row)
        suppressSelection = prev
    }

    func outlineView(_ ov: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        ((item as? FileNode) ?? root).children.count
    }
    func outlineView(_ ov: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        ((item as? FileNode) ?? root).children[index]
    }
    func outlineView(_ ov: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? FileNode)?.isDir ?? false
    }

    func outlineView(_ ov: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? FileNode else { return nil }
        let id = NSUserInterfaceItemIdentifier("cell")
        let cell = (ov.makeView(withIdentifier: id, owner: self) as? NSTableCellView) ?? makeCell(id)
        cell.textField?.stringValue = node.name
        cell.imageView?.image = NSImage(systemSymbolName: node.isDir ? "folder" : "doc.text", accessibilityDescription: nil)
        cell.imageView?.contentTintColor = node.isDir ? .controlAccentColor : .secondaryLabelColor
        return cell
    }

    private func makeCell(_ id: NSUserInterfaceItemIdentifier) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = id
        let img = NSImageView()
        img.symbolConfiguration = .init(pointSize: 12, weight: .regular)
        let tf = NSTextField(labelWithString: "")
        tf.lineBreakMode = .byTruncatingMiddle
        [img, tf].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; cell.addSubview($0) }
        cell.imageView = img
        cell.textField = tf
        NSLayoutConstraint.activate([
            img.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            img.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            img.widthAnchor.constraint(equalToConstant: 16),
            tf.leadingAnchor.constraint(equalTo: img.trailingAnchor, constant: 6),
            tf.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            tf.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    // MARK: Interaction

    @objc private func clicked() {
        guard let node = outline.item(atRow: outline.clickedRow) as? FileNode else { return }
        if node.isDir {
            outline.isItemExpanded(node) ? outline.collapseItem(node) : outline.expandItem(node)
        } else {
            controller?.open(node.url)
        }
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !suppressSelection, let node = outline.item(atRow: outline.selectedRow) as? FileNode, !node.isDir else { return }
        controller?.open(node.url)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        contextNode = outline.clickedRow >= 0 ? outline.item(atRow: outline.clickedRow) as? FileNode : nil
        func add(_ title: String, _ sel: Selector) {
            let i = menu.addItem(withTitle: title, action: sel, keyEquivalent: "")
            i.target = self
        }
        add("New Note", #selector(ctxNewNote))
        add("New Folder", #selector(ctxNewFolder))
        guard contextNode != nil else { return }
        menu.addItem(.separator())
        add("Rename…", #selector(ctxRename))
        add("Reveal in Finder", #selector(ctxReveal))
        menu.addItem(.separator())
        add("Move to Trash", #selector(ctxTrash))
    }

    private var contextFolder: URL {
        guard let n = contextNode else { return controller?.vault.root ?? URL(fileURLWithPath: NSHomeDirectory()) }
        return n.isDir ? n.url : n.url.deletingLastPathComponent()
    }

    @objc private func ctxNewNote() { controller?.promptNewNote(in: contextFolder) }
    @objc private func ctxNewFolder() { controller?.promptNewFolder(in: contextFolder) }
    @objc private func ctxRename() { if let n = contextNode { controller?.promptRename(n.url) } }
    @objc private func ctxReveal() { if let n = contextNode { NSWorkspace.shared.activateFileViewerSelecting([n.url]) } }
    @objc private func ctxTrash() { if let n = contextNode { controller?.confirmTrash(n.url) } }
}
