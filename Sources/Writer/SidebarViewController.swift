import AppKit

final class FileNode: NSObject {
    let url: URL
    let isDir: Bool
    var children: [FileNode] = []
    /// The "Pinned" group: not a real folder.
    var isPinnedGroup = false
    /// Notes inside this folder, at any depth.
    var count = 0
    init(url: URL, isDir: Bool) { self.url = url; self.isDir = isDir }
    var name: String {
        if isPinnedGroup { return "Pinned" }
        return isDir ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
    }
}

final class SidebarViewController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate {
    weak var controller: MainWindowController?
    let outline = NSOutlineView()
    private var root = FileNode(url: URL(fileURLWithPath: "/"), isDir: true)
    private var suppressSelection = false
    private var contextNode: FileNode?
    var renaming: Renaming?

    override func loadView() {
        let col = NSTableColumn(identifier: .init("name"))
        outline.addTableColumn(col)
        outline.outlineTableColumn = col
        outline.headerView = nil
        outline.style = .sourceList
        outline.floatsGroupRows = false
        outline.indentationPerLevel = 14
        outline.autoresizesOutlineColumn = false
        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.action = #selector(clicked)
        let menu = NSMenu()
        menu.delegate = self
        outline.menu = menu
        outline.registerForDraggedTypes([.fileURL])
        outline.setDraggingSourceOperationMask(.move, forLocal: true)
        outline.draggingDestinationFeedbackStyle = .sourceList

        outline.backgroundColor = .clear
        outline.rowSizeStyle = .custom
        outline.intercellSpacing = NSSize(width: 0, height: 1)

        let scroll = NSScrollView()
        scroll.documentView = outline
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false

        header.font = .systemFont(ofSize: 11, weight: .semibold)
        header.textColor = .secondaryLabelColor
        header.lineBreakMode = .byTruncatingTail
        header.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        headerCount.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        headerCount.textColor = .tertiaryLabelColor

        let addNote = HoverButton("plus", "New Note (⌘N)", size: 12, target: self, action: #selector(headerNewNote))
        let addFolder = HoverButton("folder.badge.plus", "New Folder", size: 12, target: self, action: #selector(headerNewFolder))

        let root = SurfaceView(Palette.chrome, blurs: true)
        let rule = SurfaceView(Palette.border)
        for v in [header, headerCount, addNote, addFolder, scroll, rule] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor, constant: 10),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            headerCount.leadingAnchor.constraint(equalTo: header.trailingAnchor, constant: 6),
            headerCount.firstBaselineAnchor.constraint(equalTo: header.firstBaselineAnchor),
            headerCount.trailingAnchor.constraint(lessThanOrEqualTo: addFolder.leadingAnchor, constant: -8),
            addNote.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            addNote.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            addNote.widthAnchor.constraint(equalToConstant: 26),
            addNote.heightAnchor.constraint(equalToConstant: 24),
            addFolder.trailingAnchor.constraint(equalTo: addNote.leadingAnchor, constant: -4),
            addFolder.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            addFolder.widthAnchor.constraint(equalToConstant: 26),
            addFolder.heightAnchor.constraint(equalToConstant: 24),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            rule.topAnchor.constraint(equalTo: root.topAnchor),
            rule.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            rule.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            rule.widthAnchor.constraint(equalToConstant: 1),
        ])
        view = root
    }

    private let header = NSTextField(labelWithString: "")
    private let headerCount = NSTextField(labelWithString: "")

    @discardableResult
    private func countNotes(_ n: FileNode) -> Int {
        n.count = n.children.reduce(0) { $0 + ($1.isDir ? countNotes($1) : 1) }
        return n.count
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
        countNotes(r)
        header.stringValue = v.root.lastPathComponent.uppercased()
        headerCount.stringValue = "\(r.count)"
        let pinned = Pins.list(for: v).filter { v.files.contains($0) }
        var pinGroup: FileNode?
        if !pinned.isEmpty {
            let g = FileNode(url: v.root.appendingPathComponent(".pinned", isDirectory: true), isDir: true)
            g.isPinnedGroup = true
            g.children = pinned.map { FileNode(url: $0, isDir: false) }
            r.children.insert(g, at: 0)
            pinGroup = g
        }
        root = r
        suppressSelection = true
        outline.reloadData()
        restoreExpanded(root, expanded)
        if let pinGroup { outline.expandItem(pinGroup) }
        if let cur = controller?.editor.url { select(cur) } else { outline.deselectAll(nil) }
        suppressSelection = false
    }

    /// Sidebar order: by name, or most recently modified first (folders always by name, on top).
    static var sortByDate: Bool {
        get { UserDefaults.standard.bool(forKey: "sidebarSortByDate") }
        set { UserDefaults.standard.set(newValue, forKey: "sidebarSortByDate") }
    }

    private func sortTree(_ n: FileNode) {
        var mtimes: [String: TimeInterval] = [:]
        if Self.sortByDate {
            for c in n.children where !c.isDir {
                var st = stat()
                if stat(c.url.path, &st) == 0 { mtimes[c.url.path] = TimeInterval(st.st_mtimespec.tv_sec) }
            }
        }
        n.children.sort {
            if $0.isDir != $1.isDir { return $0.isDir }
            if !$0.isDir, Self.sortByDate {
                let a = mtimes[$0.url.path] ?? 0, b = mtimes[$1.url.path] ?? 0
                if a != b { return a > b }
            }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        n.children.forEach { if $0.isDir { sortTree($0) } }
    }

    @objc func sortByName(_ sender: Any?) { Self.sortByDate = false; reload() }
    @objc func sortByModified(_ sender: Any?) { Self.sortByDate = true; reload() }

    // MARK: Drag and drop

    func outlineView(_ ov: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
        guard let n = item as? FileNode, !n.isPinnedGroup else { return nil }
        return n.url as NSURL
    }

    private func dragged(_ info: NSDraggingInfo) -> [URL] {
        (info.draggingPasteboard.readObjects(forClasses: [NSURL.self]) as? [URL]) ?? []
    }

    func outlineView(_ ov: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?,
                     proposedChildIndex index: Int) -> NSDragOperation {
        guard let v = controller?.vault, (info.draggingSource as? NSOutlineView) === outline else { return [] }
        var target = (item as? FileNode) ?? root
        if !target.isDir {   // dropping onto a note means its folder
            target = (outline.parent(forItem: target) as? FileNode) ?? root
        }
        if target.isPinnedGroup { return [] }
        // Always drop "on" the folder: the tree is sorted, positions within it mean nothing.
        ov.setDropItem(target === root ? nil : target, dropChildIndex: NSOutlineViewDropOnItemIndex)
        return dropOK(info, target, v)
    }

    private func dropOK(_ info: NSDraggingInfo, _ target: FileNode, _ v: Vault) -> NSDragOperation {
        let folder = target === root ? v.root : target.url
        for u in dragged(info) {
            if u.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path { return [] }
            if u.hasDirectoryPath, folder.path == u.path || folder.path.hasPrefix(u.path + "/") { return [] }
        }
        return .move
    }

    func outlineView(_ ov: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        guard let c = controller else { return false }
        let folder = (item as? FileNode)?.url ?? c.vault.root
        let urls = dragged(info)
        guard !urls.isEmpty else { return false }
        for u in urls { c.move(u, into: folder) }
        return true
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
        for c in n.children where !c.isPinnedGroup {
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
        let id = NSUserInterfaceItemIdentifier(node.isPinnedGroup ? "pinned" : node.isDir ? "folder" : "note")
        let cell = (ov.makeView(withIdentifier: id, owner: self) as? SidebarCell)
            ?? SidebarCell(id, folder: node.isDir, symbol: node.isPinnedGroup ? "pin" : node.isDir ? "folder" : "doc.text")
        cell.textField?.stringValue = node.name
        cell.count.stringValue = node.isDir && !node.isPinnedGroup ? "\(node.count)" : ""
        cell.toolTip = node.name
        return cell
    }

    func outlineView(_ ov: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat { 24 }

    // MARK: Interaction

    @objc private func clicked() {
        guard let node = outline.item(atRow: outline.clickedRow) as? FileNode else { return }
        if node.isDir {
            outline.isItemExpanded(node) ? outline.collapseItem(node) : outline.expandItem(node)
        } else {
            controller?.open(node.url, newTab: NSApp.currentEvent?.modifierFlags.contains(.command) ?? false)
        }
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        // ⌘-click opens in a new tab; `clicked` handles it.
        if NSApp.currentEvent?.modifierFlags.contains(.command) == true { return }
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
        menu.addItem(.separator())
        let byName = menu.addItem(withTitle: "Sort by Name", action: #selector(sortByName(_:)), keyEquivalent: "")
        byName.target = self
        byName.state = Self.sortByDate ? .off : .on
        let byDate = menu.addItem(withTitle: "Sort by Date Modified", action: #selector(sortByModified(_:)), keyEquivalent: "")
        byDate.target = self
        byDate.state = Self.sortByDate ? .on : .off
        guard let node = contextNode, !node.isPinnedGroup else { return }
        menu.addItem(.separator())
        if !node.isDir, let v = controller?.vault {
            add(Pins.list(for: v).contains(node.url) ? "Unpin" : "Pin", #selector(ctxPin))
        }
        add("Rename…", #selector(ctxRename))
        add("Reveal in Finder", #selector(ctxReveal))
        menu.addItem(.separator())
        add("Move to Trash", #selector(ctxTrash))
    }

    private var contextFolder: URL {
        guard let n = contextNode else { return controller?.vault.root ?? URL(fileURLWithPath: NSHomeDirectory()) }
        return n.isDir ? n.url : n.url.deletingLastPathComponent()
    }

    @objc private func ctxNewNote() { controller?.quickNewNote(in: contextFolder) }
    @objc private func ctxNewFolder() { controller?.quickNewFolder(in: contextFolder) }
    @objc private func headerNewNote() { controller?.newNote(nil) }
    @objc private func headerNewFolder() { controller?.newFolderHere(nil) }
    @objc private func ctxPin() {
        guard let n = contextNode, let v = controller?.vault else { return }
        Pins.toggle(n.url, in: v)
        reload()
    }
    @objc private func ctxRename() { if let n = contextNode { controller?.promptRename(n.url) } }
    @objc private func ctxReveal() { if let n = contextNode { NSWorkspace.shared.activateFileViewerSelecting([n.url]) } }
    @objc private func ctxTrash() { if let n = contextNode { controller?.confirmTrash(n.url) } }
}

/// A sidebar row: icon, name and (for folders) how many notes are inside.
final class SidebarCell: NSTableCellView {
    let count = NSTextField(labelWithString: "")

    init(_ id: NSUserInterfaceItemIdentifier, folder: Bool, symbol: String) {
        super.init(frame: .zero)
        identifier = id
        let tf = NSTextField(labelWithString: "")
        tf.lineBreakMode = .byTruncatingTail
        tf.font = .systemFont(ofSize: 12.5, weight: folder ? .medium : .regular)
        tf.textColor = folder ? .secondaryLabelColor : .labelColor
        tf.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let img = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!)
        img.symbolConfiguration = .init(pointSize: 11, weight: .regular)
        img.contentTintColor = .tertiaryLabelColor
        count.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        count.textColor = .tertiaryLabelColor
        count.alignment = .right
        count.setContentCompressionResistancePriority(.required, for: .horizontal)
        for v in [img, tf, count] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        textField = tf
        imageView = img
        NSLayoutConstraint.activate([
            img.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            img.centerYAnchor.constraint(equalTo: centerYAnchor),
            img.widthAnchor.constraint(equalToConstant: 15),
            tf.leadingAnchor.constraint(equalTo: img.trailingAnchor, constant: 6),
            tf.centerYAnchor.constraint(equalTo: centerYAnchor),
            tf.trailingAnchor.constraint(lessThanOrEqualTo: count.leadingAnchor, constant: -6),
            count.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            count.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { imageView?.contentTintColor = backgroundStyle == .emphasized ? .labelColor : .tertiaryLabelColor }
    }
}

// MARK: Inline rename (new notes and folders)

extension SidebarViewController: NSTextFieldDelegate {
    /// Puts the row's name into editing, all selected.
    func beginRename(_ url: URL) {
        select(url)
        let row = outline.selectedRow
        guard row >= 0, let tf = (outline.view(atColumn: 0, row: row, makeIfNecessary: true) as? SidebarCell)?.textField else { return }
        renaming = Renaming(url: url, field: tf, original: tf.stringValue)
        tf.isEditable = true
        tf.isSelectable = true
        tf.focusRingType = .none
        tf.delegate = self
        // A small inline field: editor-coloured, with an accent outline.
        tf.drawsBackground = true
        tf.backgroundColor = Palette.editor
        tf.wantsLayer = true
        tf.layer?.cornerRadius = 4
        tf.layer?.borderWidth = 1
        tf.layer?.borderColor = Palette.accent.cgColor
        outline.deselectAll(nil)
        view.window?.makeFirstResponder(tf)
        tf.currentEditor()?.selectAll(nil)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        guard let r = renaming, control === r.field else { return false }
        if sel == #selector(NSResponder.cancelOperation(_:)) {
            r.field.stringValue = r.original
            view.window?.makeFirstResponder(nil)
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ note: Notification) {
        guard let r = renaming, note.object as? NSTextField === r.field else { return }
        renaming = nil
        r.field.isEditable = false
        r.field.isSelectable = false
        r.field.delegate = nil
        r.field.drawsBackground = false
        r.field.layer?.borderWidth = 0
        let name = r.field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let isNote = !r.url.hasDirectoryPath
        DispatchQueue.main.async { [weak self] in
            guard let c = self?.controller else { return }
            if !name.isEmpty, name != r.original { c.rename(r.url, to: name) } else { r.field.stringValue = r.original }
            if isNote { c.focusEditor() }
        }
    }
}

struct Renaming {
    let url: URL
    let field: NSTextField
    let original: String
}
