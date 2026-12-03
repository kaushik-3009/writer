import UniformTypeIdentifiers
import AppKit

private extension NSToolbarItem.Identifier {
    static let newNote = Self("newNote")
    static let search = Self("search")
    static let actions = Self("actions")
    static let sidebarButton = Self("sidebarButton")
    static let backlinks = Self("backlinks")
    static let tabs = Self("tabs")
    static let panes = Self("panes")
}

final class MainWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSMenuItemValidation {
    let vault: Vault
    let sidebar = SidebarViewController()
    let editor: EditorViewController
    let inspector = InspectorViewController()
    var backlinks: BacklinksViewController { inspector.backlinks }
    private let split = NSSplitViewController()
    private var inspectorItem: NSSplitViewItem!
    private var outlineWork: DispatchWorkItem?
    private weak var inspectorButton: HoverButton?
    private weak var panesItem: NSToolbarItem?
    private(set) var recent: [URL] = []
    private var back: [URL] = []
    private var forward: [URL] = []
    private(set) lazy var switcher = QuickSwitcher(controller: self)
    private var backlinkWork: DispatchWorkItem?

    /// Called when the window closes, so the app can forget it.
    var onClose: ((MainWindowController) -> Void)?
    var onBecameKey: ((MainWindowController) -> Void)?

    private var lastNoteKey: String { "lastNote:" + vault.root.path }
    private var tabsKey: String { "tabs:" + vault.root.path }

    /// Open notes, in tab order. The editor always shows `tabs[activeTab]`.
    private(set) var tabs: [URL] = []
    private(set) var activeTab = 0
    /// The next note opened goes into a new tab (⌘T, ⌘-click).
    private var nextOpenInNewTab = false

    /// Shown at the right of the status bar, e.g. "Notes  ⌃2".
    var vaultLabel = "" { didSet { editor.statusSuffix = vaultLabel } }

    static let defaultFontSize: CGFloat = 16

    static var fontSize: CGFloat {
        let v = UserDefaults.standard.double(forKey: "fontSize")
        return v > 0 ? CGFloat(v) : defaultFontSize
    }

    init(vault: Vault, autosaveName: String = "WriterMainWindow", cascadeFrom: NSWindow? = nil) {
        self.vault = vault
        editor = EditorViewController(fontSize: Self.fontSize)
        editor.vault = vault
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 720),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        super.init(window: w)
        w.delegate = self
        shouldCascadeWindows = false
        w.minSize = NSSize(width: 520, height: 320)
        w.tabbingMode = .disallowed

        sidebar.controller = self
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.minimumThickness = 180
        sidebarItem.maximumThickness = 420
        let editorItem = NSSplitViewItem(viewController: editor)
        editorItem.minimumThickness = 320
        inspectorItem = NSSplitViewItem(inspectorWithViewController: inspector)
        inspectorItem.minimumThickness = 240
        inspectorItem.maximumThickness = 520
        inspectorItem.canCollapse = true
        [sidebarItem, editorItem, inspectorItem].forEach(split.addSplitViewItem)
        let splitKey = "WriterSplit2"
        let firstRun = UserDefaults.standard.object(forKey: "NSSplitView Subview Frames " + splitKey) == nil
        split.splitView.autosaveName = splitKey
        w.contentViewController = split

        let tb = NSToolbar(identifier: "main")
        tb.delegate = self
        tb.displayMode = .iconOnly
        w.toolbar = tb
        w.toolbarStyle = .unified
        // Minimal chrome: no title text, and the editor runs up under the toolbar.
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true

        // Read our saved frame before AppKit does: when the saved screen size doesn't match exactly
        // (it shifts by a point as the menu bar or Dock change), AppKit recenters the window on the main
        // display. Enable autosave first (it applies AppKit's version), then put back our own.
        let saved = Self.savedFrame(autosaveName)
        w.setFrameAutosaveName(autosaveName)
        if let saved {
            w.setFrame(Self.onItsScreen(saved), display: false)
        } else if let other = cascadeFrom {
            // Same size as the window it came from, offset down and to the right.
            var f = other.frame
            f.origin.x += 28
            f.origin.y -= 28
            if let v = other.screen?.visibleFrame, f.maxX > v.maxX { f.origin.x = max(v.minX, other.frame.minX - 28) }
            if let v = other.screen?.visibleFrame, f.minY < v.minY { f.size.height -= v.minY - f.minY; f.origin.y = v.minY }
            w.setFrame(Self.onItsScreen(f), display: false)
        } else {
            w.setContentSize(NSSize(width: 1100, height: 720))
            w.center()
        }

        _ = editor.view
        // The side panel is open until you close it (the split view's own autosave doesn't get a say).
        inspectorItem.isCollapsed = !Self.inspectorWanted
        showPanes(!inspectorItem.isCollapsed)
        if firstRun {
            w.layoutIfNeeded()
            split.splitView.setPosition(250, ofDividerAt: 0)
        }
        editor.textView.noteNames = { [weak self] in self?.vault.titles ?? [] }
        editor.textView.onFollowLink = { [weak self] in self?.followLink($0) }
        editor.onSaved = { [weak self] in self?.updateTitle() }
        editor.onClosed = { [weak self] in self?.updateTitle(); self?.backlinks.show([], linkingTo: "") }
        backlinks.onOpen = { [weak self] url, range in self?.open(url, reveal: range) }
        inspector.graph.controller = self
        inspector.outline.onJump = { [weak self] r in self?.editor.reveal(r) }
        inspector.onChange = { [weak self] _ in self?.refreshInspector(delay: 0) }
        editor.onEdited = { [weak self] in
            self?.refreshOutline(delay: 0.4)
            self?.refreshProperties()
        }
        inspector.properties.onWrite = { [weak self] fm in self?.writeFrontMatter(fm) }
        editor.onSelectionMoved = { [weak self] in
            guard let self, self.inspector.pane == .outline, !self.inspectorItem.isCollapsed else { return }
            self.inspector.outline.highlight(at: self.editor.textView.selectedRange().location)
        }
        vault.onChange = { [weak self] structural in self?.vaultChanged(structural) }

        editor.tabStrip.onSelect = { [weak self] i in self?.selectTab(i) }
        editor.tabStrip.onClose = { [weak self] i in self?.closeTab(at: i) }
        editor.tabStrip.onNew = { [weak self] in self?.newTab(nil) }
        switcher.onDismiss = { [weak self] in self?.nextOpenInNewTab = false }
        vaultLabel = vault.root.lastPathComponent

        sidebar.reload()
        let savedTabs = (UserDefaults.standard.stringArray(forKey: tabsKey) ?? [])
            .map { URL(fileURLWithPath: $0) }.filter { vault.contains($0) }.map { vault.fileURL($0.path) }
        if !savedTabs.isEmpty {
            tabs = savedTabs
            activeTab = min(max(0, UserDefaults.standard.integer(forKey: tabsKey + ":active")), savedTabs.count - 1)
            open(savedTabs[activeTab])
        } else if let last = UserDefaults.standard.string(forKey: lastNoteKey), vault.contains(URL(fileURLWithPath: last)) {
            open(vault.fileURL(last))
        } else if let first = vault.files.first {
            open(first)
        }
        updateTitle()
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The frame AppKit autosaved ("x y w h ..."). Read directly, because `setFrameUsingName` moves a
    /// frame that hangs off its screen to the main display — e.g. from the laptop to an external monitor.
    private static func savedFrame(_ name: String) -> NSRect? {
        guard let s = UserDefaults.standard.string(forKey: "NSWindow Frame " + name) else { return nil }
        let n = s.split(separator: " ").compactMap { Double($0) }
        guard n.count >= 4, n[2] > 100, n[3] > 100 else { return nil }
        return NSRect(x: n[0], y: n[1], width: n[2], height: n[3])
    }

    /// Fits `f` fully onto the screen it overlaps most, so the window reopens where it was.
    private static func onItsScreen(_ f: NSRect) -> NSRect {
        func overlap(_ s: NSScreen) -> CGFloat {
            let i = s.visibleFrame.intersection(f)
            return i.isNull ? 0 : i.width * i.height
        }
        guard let screen = NSScreen.screens.max(by: { overlap($0) < overlap($1) }), overlap(screen) > 0,
              let v = Optional(screen.visibleFrame) else { return f }
        var r = f
        r.size.width = min(r.width, v.width)
        r.size.height = min(r.height, v.height)
        r.origin.x = min(max(r.minX, v.minX), v.maxX - r.width)
        r.origin.y = min(max(r.minY, v.minY), v.maxY - r.height)
        return r
    }

    // MARK: Opening notes

    func open(_ url: URL, reveal range: NSRange? = nil, recordHistory: Bool = true, newTab: Bool = false) {
        let url = vault.fileURL(url.path)
        let previous = editor.url
        guard editor.open(url) else { return }
        placeInTab(url, newTab: newTab || nextOpenInNewTab)
        nextOpenInNewTab = false
        if recordHistory, let previous, previous.path != url.path {
            back.append(previous)
            if back.count > 100 { back.removeFirst() }
            forward.removeAll()
        }
        if let range { editor.reveal(range) }
        recent.removeAll { $0.path == url.path }
        recent.insert(url, at: 0)
        if recent.count > 30 { recent.removeLast() }
        sidebar.select(url)
        updateTitle()
        refreshInspector(delay: 0)
        UserDefaults.standard.set(url.path, forKey: lastNoteKey)
    }

    // MARK: Tabs

    /// Shows `url` in its tab if it has one; otherwise in a new tab or in place of the current one.
    private func placeInTab(_ url: URL, newTab: Bool) {
        if let i = tabs.firstIndex(where: { $0.path == url.path }) {
            activeTab = i
        } else if tabs.isEmpty {
            tabs = [url]
            activeTab = 0
        } else if newTab {
            activeTab = min(activeTab + 1, tabs.count)
            tabs.insert(url, at: activeTab)
        } else {
            tabs[min(activeTab, tabs.count - 1)] = url
        }
        tabsChanged()
    }

    private func tabsChanged() {
        activeTab = tabs.isEmpty ? 0 : min(activeTab, tabs.count - 1)
        let titles = tabs.map { vault.title($0) }
        editor.tabStrip.set(tabs.enumerated().map { i, u in
            // Two tabs with the same name: say which folder each is in.
            let dup = titles.filter { $0 == titles[i] }.count > 1
            let folder = (vault.relativePath(u) as NSString).deletingLastPathComponent
            return TabStrip.Tab(title: dup && !folder.isEmpty ? "\(titles[i]) · \(folder)" : titles[i],
                                subtitle: vault.relativePath(u))
        }, active: activeTab)
        UserDefaults.standard.set(tabs.map(\.path), forKey: tabsKey)
        UserDefaults.standard.set(activeTab, forKey: tabsKey + ":active")
    }

    func selectTab(_ i: Int) {
        guard tabs.indices.contains(i) else { return }
        activeTab = i
        open(tabs[i])
    }

    func closeTab(at i: Int) {
        guard tabs.indices.contains(i) else { return }
        editor.saveNow()
        let wasActive = i == activeTab
        tabs.remove(at: i)
        if tabs.isEmpty {
            tabsChanged()
            editor.close()
            return
        }
        if i < activeTab || (wasActive && i == tabs.count) { activeTab -= 1 }
        if wasActive { open(tabs[activeTab], recordHistory: false) } else { tabsChanged() }
    }

    /// Drops tabs whose notes are gone (trashed, or deleted outside Writer).
    private func pruneTabs() {
        let current = editor.url?.path
        let before = tabs.count
        // A note the last scan hasn't seen yet (created a moment ago) still exists: keep its tab.
        tabs.removeAll { !vault.contains($0) && !FileManager.default.fileExists(atPath: $0.path) }
        guard tabs.count != before else { return }
        if let current, let i = tabs.firstIndex(where: { $0.path == current }) {
            activeTab = i
            tabsChanged()
        } else if tabs.isEmpty {
            tabsChanged()
            if editor.url != nil { editor.close() }
        } else {
            activeTab = min(activeTab, tabs.count - 1)
            open(tabs[activeTab], recordHistory: false)
        }
    }

    @objc func newTab(_ sender: Any?) {
        nextOpenInNewTab = true
        switcher.show(.files)
    }

    @objc func closeTabOrWindow(_ sender: Any?) {
        if tabs.count > 1 { closeTab(at: activeTab) } else { window?.performClose(sender) }
    }

    @objc func nextTab(_ sender: Any?) {
        guard tabs.count > 1 else { return }
        selectTab((activeTab + 1) % tabs.count)
    }

    @objc func previousTab(_ sender: Any?) {
        guard tabs.count > 1 else { return }
        selectTab((activeTab + tabs.count - 1) % tabs.count)
    }

    func createAndOpen(_ name: String, in folder: URL) {
        editor.saveNow()
        guard let url = vault.createNote(named: name, in: folder) else { NSSound.beep(); return }
        sidebar.reload()
        open(url)
    }

    func followLink(_ raw: String) {
        if raw.hasPrefix("wiki:") {
            var target = String(raw.dropFirst(5))
            if let bar = target.firstIndex(of: "|") { target = String(target[..<bar]) }
            var heading: String?
            if let hash = target.firstIndex(of: "#") {
                heading = String(target[target.index(after: hash)...])
                target = String(target[..<hash])
            }
            target = target.trimmingCharacters(in: .whitespaces)
            if target.isEmpty {
                if let heading { editor.revealHeading(heading) }
                return
            }
            if let u = vault.resolve(target) {
                open(u)
            } else {
                createAndOpen(target, in: vault.root)
            }
            if let heading { editor.revealHeading(heading) }
        } else if raw.hasPrefix("tag:") {
            searchTag(String(raw.dropFirst(4)))
        } else if raw.hasPrefix("url:") {
            let s = String(raw.dropFirst(4))
            if let u = URL(string: s), let scheme = u.scheme?.lowercased() {
                if ["http", "https", "mailto"].contains(scheme) { NSWorkspace.shared.open(u) }
                return
            }
            let decoded = s.removingPercentEncoding ?? s
            var path = decoded
            var heading: String?
            if let hash = path.firstIndex(of: "#") {
                heading = String(path[path.index(after: hash)...]).replacingOccurrences(of: "-", with: " ")
                path = String(path[..<hash])
            }
            if path.isEmpty {
                if let heading { editor.revealHeading(heading) }
                return
            }
            let base = editor.url?.deletingLastPathComponent() ?? vault.root
            let u = URL(fileURLWithPath: path, relativeTo: base).standardizedFileURL
            if vault.contains(u) {
                open(u)
                if let heading { editor.revealHeading(heading) }
            } else if FileManager.default.fileExists(atPath: u.path) {
                NSWorkspace.shared.open(u)
            } else {
                NSSound.beep()
            }
        }
    }

    private func updateTitle() {
        guard let w = window else { return }
        if let u = editor.url {
            w.title = vault.title(u)
            let folder = (vault.relativePath(u) as NSString).deletingLastPathComponent
            let words = "\(editor.wordCount) word\(editor.wordCount == 1 ? "" : "s")"
            w.subtitle = folder.isEmpty ? words : "\(folder) · \(words)"
            w.representedURL = u
        } else {
            w.title = vault.root.lastPathComponent
            w.subtitle = "\(vault.files.count) notes"
            w.representedURL = nil
        }
    }

    private func vaultChanged(_ structural: Bool) {
        if structural { sidebar.reload(); pruneTabs() }
        editor.reloadFromDiskIfNeeded()
        updateTitle()
        if structural { inspector.graph.invalidate() }
        refreshInspector(delay: 0.8)
    }

    /// Updates whichever side-panel pane is showing (none of them do work while hidden).
    private func refreshInspector(delay: TimeInterval) {
        guard !inspectorItem.isCollapsed else { return }
        switch inspector.pane {
        case .backlinks: refreshBacklinks(delay: delay)
        case .outline: refreshOutline(delay: 0)
        case .graph: inspector.graph.refresh()
        case .properties: refreshProperties()
        }
    }

    private func refreshOutline(delay: TimeInterval) {
        outlineWork?.cancel()
        guard !inspectorItem.isCollapsed, inspector.pane == .outline else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.inspector.outline.update(self.editor.storage.string as NSString, fences: self.editor.highlighter.fences)
            self.inspector.outline.highlight(at: self.editor.textView.selectedRange().location)
        }
        outlineWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func refreshProperties() {
        guard !inspectorItem.isCollapsed, inspector.pane == .properties, !inspector.properties.isEditing else { return }
        inspector.properties.update(editor.storage.string as NSString)
    }

    /// Replaces (or adds, or removes) the note's front matter block, as one undoable edit.
    func writeFrontMatter(_ fm: FrontMatter) {
        guard editor.url != nil, let tv = editor.textView else { return }
        let ns = editor.storage.string as NSString
        let range = FrontMatter.split(ns)?.range ?? NSRange(location: 0, length: 0)
        var text = fm.block()
        // A new block at the top gets a blank line before the note's first line.
        if range.length == 0, !text.isEmpty, ns.length > 0, !ns.hasPrefix("\n") { text += "\n" }
        // Removing the block also takes the blank line after it.
        var r = range
        if text.isEmpty, NSMaxRange(r) < ns.length, ns.character(at: NSMaxRange(r)) == 10 { r.length += 1 }
        guard tv.shouldChangeText(in: r, replacementString: text) else { return }
        editor.storage.replaceCharacters(in: r, with: text)
        tv.didChangeText()
        tv.undoManager?.setActionName("Edit Properties")
    }

    private func refreshBacklinks(delay: TimeInterval) {
        backlinkWork?.cancel()
        guard !inspectorItem.isCollapsed, inspector.pane == .backlinks, let url = editor.url else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.vault.backlinks(to: url) { [weak self] matches in
                guard let self, self.editor.url?.path == url.path else { return }
                self.backlinks.show(matches, linkingTo: self.vault.title(url))
            }
        }
        backlinkWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func saveNow() { editor.saveNow() }

    // MARK: Prompts & file operations

    private func prompt(_ title: String, value: String, ok: String, _ completion: @escaping (String) -> Void) {
        guard let w = window else { return }
        let alert = NSAlert()
        alert.messageText = title
        alert.addButton(withTitle: ok)
        alert.addButton(withTitle: "Cancel")
        let tf = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        tf.stringValue = value
        alert.accessoryView = tf
        alert.beginSheetModal(for: w) { resp in
            guard resp == .alertFirstButtonReturn else { return }
            let s = tf.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty { completion(s) }
        }
        alert.window.makeFirstResponder(tf)
        tf.selectText(nil)
    }

    func promptNewNote(in folder: URL) {
        prompt("New Note", value: "Untitled", ok: "Create") { [weak self] name in
            self?.createAndOpen(name, in: folder)
        }
    }

    func promptNewFolder(in folder: URL) {
        prompt("New Folder", value: "New Folder", ok: "Create") { [weak self] name in
            guard let self else { return }
            if self.vault.createFolder(named: name, in: folder) == nil { NSSound.beep() }
            self.sidebar.reload()
        }
    }

    func promptRename(_ url: URL) {
        let isDir = url.hasDirectoryPath
        let current = isDir ? url.lastPathComponent : vault.title(url)
        prompt("Rename “\(current)”", value: current, ok: "Rename") { [weak self] name in
            self?.rename(url, to: name)
        }
    }

    /// Moves a note or folder into another folder (sidebar drag and drop).
    func move(_ url: URL, into folder: URL) {
        editor.saveNow()
        do {
            let dest = try vault.move(url, into: folder)
            didMove(url, to: dest)
        } catch {
            presentError(error)
        }
    }

    /// After a rename or move: follow the open note, fix history, refresh the sidebar.
    private func didMove(_ url: URL, to dest: URL) {
        Pins.moved(url, to: dest, in: vault)
        if let cur = editor.url, cur.path == url.path || cur.path.hasPrefix(url.path + "/") {
            editor.retarget(vault.fileURL(dest.path + cur.path.dropFirst(url.path.count)))
        }
        let fix: (URL) -> URL = { [vault] u in
            u.path == url.path || u.path.hasPrefix(url.path + "/")
                ? vault.fileURL(dest.path + u.path.dropFirst(url.path.count)) : u
        }
        recent = recent.map(fix)
        tabs = tabs.map(fix)
        tabsChanged()
        back = back.map(fix)
        forward = forward.map(fix)
        sidebar.reload()
        editor.reloadFromDiskIfNeeded()
        updateTitle()
        if let u = editor.url { UserDefaults.standard.set(u.path, forKey: lastNoteKey) }
    }

    func confirmTrash(_ url: URL) {
        guard let w = window else { return }
        let alert = NSAlert()
        alert.messageText = "Move “\(url.deletingPathExtension().lastPathComponent)” to the Trash?"
        alert.informativeText = url.hasDirectoryPath ? "The folder and everything in it will be moved to the Trash." : "You can restore it from the Trash in Finder."
        alert.addButton(withTitle: "Move to Trash")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: w) { [weak self] resp in
            guard let self, resp == .alertFirstButtonReturn else { return }
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                self.vault.rescan()
                self.pruneTabs()
                if let cur = self.editor.url, cur.path == url.path || cur.path.hasPrefix(url.path + "/") {
                    self.editor.close()
                }
                self.sidebar.reload()
                self.updateTitle()
            } catch {
                self.presentError(error)
            }
        }
    }

    // MARK: Menu actions

    private var currentFolder: URL { editor.url?.deletingLastPathComponent() ?? vault.root }

    @objc func newNote(_ sender: Any?) { quickNewNote(in: currentFolder) }

    /// One click: the note is made and opened at once, and its name is ready to type in the sidebar
    /// (Return keeps it, Esc leaves “Untitled”). With the sidebar hidden, a name field instead.
    func quickNewNote(in folder: URL) {
        guard !sidebarCollapsed else { promptNewNote(in: folder); return }
        editor.saveNow()
        guard let url = vault.createNote(named: "Untitled", in: folder) else { NSSound.beep(); return }
        sidebar.reload()
        open(url)
        sidebar.beginRename(url)
    }

    /// The same for folders: made at once, name ready to type.
    func quickNewFolder(in folder: URL) {
        guard !sidebarCollapsed else { promptNewFolder(in: folder); return }
        guard let url = vault.createFolder(named: "New Folder", in: folder) else { NSSound.beep(); return }
        sidebar.reload()
        sidebar.beginRename(url)
    }

    @objc func newFolderHere(_ sender: Any?) { quickNewFolder(in: currentFolder) }

    private var sidebarCollapsed: Bool { split.splitViewItems.first?.isCollapsed ?? true }

    func focusEditor() { window?.makeFirstResponder(editor.textView) }

    /// Renames a note or folder, fixing links to a renamed note.
    func rename(_ url: URL, to name: String) {
        let isDir = url.hasDirectoryPath
        let current = isDir ? url.lastPathComponent : vault.title(url)
        guard name != current else { return }
        editor.saveNow()
        do {
            let dest = try vault.rename(url, to: name)
            if !isDir, vault.title(dest) != current { vault.updateLinks(from: current, to: vault.title(dest)) }
            didMove(url, to: dest)
        } catch {
            presentError(error)
        }
    }

    /// File ▸ New Note from Template: pick a template and a name; fill-ins are filled.
    @objc func newNoteFromTemplate(_ sender: Any?) {
        guard let w = window else { return }
        let templates = Templates.list(in: vault)
        let alert = NSAlert()
        guard !templates.isEmpty else {
            alert.messageText = "No templates yet"
            alert.informativeText = "Templates are notes in the “\(Templates.folderName)” folder. They can use {{title}}, {{date}}, {{time}} and {{date:YYYY-MM-DD}}. Create the folder with a sample meeting template?"
            alert.addButton(withTitle: "Create Sample")
            alert.addButton(withTitle: "Cancel")
            alert.beginSheetModal(for: w) { [weak self] resp in
                guard let self, resp == .alertFirstButtonReturn else { return }
                let dir = Templates.folder(in: self.vault)
                guard let u = self.vault.createNote(named: "Meeting", in: dir, contents: Templates.sample) else { NSSound.beep(); return }
                self.sidebar.reload()
                self.open(u)
            }
            return
        }
        alert.messageText = "New Note from Template"
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")
        let pick = NSPopUpButton(frame: NSRect(x: 0, y: 32, width: 280, height: 26))
        pick.addItems(withTitles: templates.map { vault.title($0) })
        let name = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        name.stringValue = "Untitled"
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 60))
        box.addSubview(pick)
        box.addSubview(name)
        alert.accessoryView = box
        // Never put new notes among the templates themselves.
        let folder = currentFolder.standardizedFileURL.path.hasPrefix(Templates.folder(in: vault).standardizedFileURL.path) ? vault.root : currentFolder
        alert.beginSheetModal(for: w) { [weak self] resp in
            guard let self, resp == .alertFirstButtonReturn else { return }
            let title = name.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return }
            self.createFromTemplate(templates[pick.indexOfSelectedItem], named: title, in: folder)
        }
        alert.window.makeFirstResponder(name)
        name.selectText(nil)
    }

    @discardableResult
    func createFromTemplate(_ template: URL, named title: String, in folder: URL) -> URL? {
        editor.saveNow()
        let body = Templates.fill(Vault.read(template) ?? "", title: (title as NSString).lastPathComponent)
        guard let u = vault.createNote(named: title, in: folder, contents: body) else { NSSound.beep(); return nil }
        sidebar.reload()
        open(u)
        return u
    }
    @objc func newFolder(_ sender: Any?) { promptNewFolder(in: vault.root) }
    @objc func quickOpen(_ sender: Any?) { editor.saveNow(); switcher.show(.files) }
    @objc func searchVault(_ sender: Any?) { editor.saveNow(); switcher.show(.content) }
    @objc func jumpToHeading(_ sender: Any?) { switcher.show(.headings) }
    @objc func commandPalette(_ sender: Any?) { switcher.show(.commands) }
    func searchTag(_ tag: String) { editor.saveNow(); switcher.show(.content, query: tag) }
    @objc func renameCurrent(_ sender: Any?) { if let u = editor.url { promptRename(u) } }
    @objc func trashCurrent(_ sender: Any?) { if let u = editor.url { confirmTrash(u) } }
    @objc func revealCurrent(_ sender: Any?) {
        NSWorkspace.shared.activateFileViewerSelecting([editor.url ?? vault.root])
    }

    @objc func openToday(_ sender: Any?) {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let name = f.string(from: Date())
        let folderPath = Settings.dailyFolder
        let folder = folderPath.isEmpty ? vault.root : vault.root.appendingPathComponent(folderPath, isDirectory: true)
        let path = folder.appendingPathComponent(name + ".md")
        if FileManager.default.fileExists(atPath: path.path) { open(path); return }
        if let u = vault.resolve(name) { open(u); return }
        editor.saveNow()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var body = ""
        let tpl = vault.root.appendingPathComponent(Settings.dailyTemplate)
        if !Settings.dailyTemplate.isEmpty, let t = Vault.read(tpl) {
            body = Templates.fill(t, title: name)
        }
        guard let u = vault.createNote(named: name, in: folder, contents: body) else { NSSound.beep(); return }
        sidebar.reload()
        open(u)
    }

    @objc func showGraph(_ sender: Any?) { togglePane(.graph) }
    @objc func toggleOutline(_ sender: Any?) { togglePane(.outline) }
    @objc func toggleProperties(_ sender: Any?) { togglePane(.properties) }

    // Folding works wherever focus is (the sidebar, the side panel), so these go through the window.
    @objc func foldSection(_ sender: Any?) { editor.textView.foldSection(sender) }
    @objc func unfoldSection(_ sender: Any?) { editor.textView.unfoldSection(sender) }
    @objc func foldAll(_ sender: Any?) { editor.textView.foldAll(sender) }
    @objc func unfoldAll(_ sender: Any?) { editor.textView.unfoldAll(sender) }

    @objc func togglePin(_ sender: Any?) {
        guard let u = editor.url else { return }
        Pins.toggle(u, in: vault)
        sidebar.reload()
    }

    @objc func openRandomNote(_ sender: Any?) {
        let others = vault.files.filter { $0.path != editor.url?.path }
        guard let u = others.randomElement() else { NSSound.beep(); return }
        open(u)
    }

    @objc func goBack(_ sender: Any?) {
        guard let u = back.popLast() else { return }
        if let cur = editor.url { forward.append(cur) }
        open(u, recordHistory: false)
    }

    @objc func goForward(_ sender: Any?) {
        guard let u = forward.popLast() else { return }
        if let cur = editor.url { back.append(cur) }
        open(u, recordHistory: false)
    }

    @objc func toggleBacklinks(_ sender: Any?) { togglePane(.backlinks) }

    /// Shows `pane` in the side panel; hides the panel if that pane is already showing.
    func togglePane(_ pane: InspectorViewController.Pane) {
        let visible = !inspectorItem.isCollapsed
        if visible && inspector.pane == pane {
            inspectorItem.animator().isCollapsed = true
            UserDefaults.standard.set(false, forKey: "showBacklinks")
            inspectorButton?.isOn = false
            showPanes(false)
            return
        }
        if inspector.pane != pane { inspector.show(pane) }
        if !visible {
            inspectorItem.animator().isCollapsed = false
            UserDefaults.standard.set(true, forKey: "showBacklinks")
            inspectorButton?.isOn = true
            showPanes(true)
        }
        refreshInspector(delay: 0)
    }

    /// The title bar's panel switcher shows only while the panel does.
    private func showPanes(_ on: Bool) {
        if #available(macOS 15.0, *) { panesItem?.isHidden = !on } else { inspector.switcher.isHidden = !on }
    }

    /// Open by default; closed only once you've closed it.
    static var inspectorWanted: Bool {
        UserDefaults.standard.object(forKey: "showBacklinks") == nil || UserDefaults.standard.bool(forKey: "showBacklinks")
    }

    /// The title bar's panel button: shows or hides the side panel on its current pane.
    @objc func toggleInspector(_ sender: Any?) {
        let open = inspectorItem.isCollapsed
        inspectorItem.animator().isCollapsed = !open
        UserDefaults.standard.set(open, forKey: "showBacklinks")
        if open { refreshInspector(delay: 0) }
        inspectorButton?.isOn = open
        showPanes(open)
    }

    private func paneShowing(_ p: InspectorViewController.Pane) -> Bool { !inspectorItem.isCollapsed && inspector.pane == p }

    private func setFontSize(_ size: CGFloat) {
        let s = min(32, max(10, size))
        UserDefaults.standard.set(Double(s), forKey: "fontSize")
        editor.applyTheme(Theme(size: s))
    }
    @objc func biggerText(_ sender: Any?) { setFontSize(Self.fontSize + 1) }
    @objc func smallerText(_ sender: Any?) { setFontSize(Self.fontSize - 1) }
    @objc func actualSizeText(_ sender: Any?) { setFontSize(Self.defaultFontSize) }

    @objc func toggleSyntax(_ sender: Any?) { editor.livePreview.toggle() }

    // MARK: Output

    /// The note as HTML, with formulas and diagrams rendered to embedded pictures first.
    private func currentHTML(_ done: @escaping (_ html: String, _ title: String) -> Void) {
        guard let url = editor.url else { return }
        let title = vault.title(url)
        let md = editor.storage.string
        let fr = FigureRenderer.shared
        func req(_ k: FigureRenderer.Kind, _ s: String) -> FigureRenderer.Request {
            .init(kind: k, source: s.trimmingCharacters(in: .whitespacesAndNewlines), dark: false, size: 15)
        }
        let wanted = MarkdownHTML.figureSources(md).map { req($0.0, $0.1) }
        fr.prepare(wanted) {
            let html = MarkdownHTML.render(md, title: title, figures: { k, s in
                guard let f = fr.cached(req(k, s).key), let tiff = f.image.tiffRepresentation,
                      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return nil }
                let style = k == .inlineMath ? " style=\"vertical-align:-\(Int(f.descent.rounded()))px\"" : ""
                return "<img class=\"figure\" alt=\"\(MarkdownHTML.escape(s))\" width=\"\(Int(f.size.width))\" height=\"\(Int(f.size.height))\"\(style) src=\"data:image/png;base64,\(png.base64EncodedString())\">"
            })
            done(html, title)
        }
    }

    private static func attributed(_ html: String) -> NSAttributedString? {
        NSAttributedString(html: Data(html.utf8), options: [.characterEncoding: String.Encoding.utf8.rawValue],
                           documentAttributes: nil)
    }

    @objc func printNote(_ sender: Any?) {
        currentHTML { [weak self] html, title in self?.print(html, title: title) }
    }

    private func print(_ html: String, title: String) {
        guard let text = Self.attributed(html), let window else { return }
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isVerticallyCentered = false
        info.topMargin = 54; info.bottomMargin = 54; info.leftMargin = 60; info.rightMargin = 60
        let width = info.paperSize.width - info.leftMargin - info.rightMargin
        let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100))
        tv.textStorage?.setAttributedString(text)
        tv.sizeToFit()
        let op = NSPrintOperation(view: tv, printInfo: info)
        op.jobTitle = title
        op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    @objc func exportHTML(_ sender: Any?) {
        currentHTML { [weak self] html, title in self?.save(html, title: title) }
    }

    private func save(_ html: String, title: String) {
        guard let window else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = title + ".html"
        panel.allowedContentTypes = [.html]
        panel.beginSheetModal(for: window) { r in
            guard r == .OK, let u = panel.url else { return }
            do { try html.write(to: u, atomically: true, encoding: .utf8) } catch { NSSound.beep() }
        }
    }

    /// File ▸ Publish as Web Page: one standalone page with pictures embedded.
    @objc func publishWebPage(_ sender: Any?) {
        guard let url = editor.url else { return }
        let md = editor.storage.string
        let fm = FrontMatter.split(md as NSString).flatMap { FrontMatter.parse($0.body) }
        func field(_ k: String) -> String? {
            guard case .text(let v)? = fm?.fields.first(where: { $0.key.lowercased() == k })?.value, !v.isEmpty else { return nil }
            return v
        }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        let date = field("date").flatMap { df.date(from: String($0.prefix(10))) }
            ?? (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let words = md.split { $0.isWhitespace || $0.isNewline }.count
        currentHTML { [weak self] doc, title in
            guard let self, let window = self.window else { return }
            let meta = WebPage.Meta(title: field("title") ?? title, date: date, words: words, accent: WebPage.css(Palette.accent))
            let page = WebPage.make(from: doc, meta: meta) { self.vault.attachment($0, from: url) }
            let panel = NSSavePanel()
            panel.nameFieldStringValue = WebPage.slug(meta.title) + ".html"
            panel.allowedContentTypes = [.html]
            panel.message = "One self-contained page: upload it to any static host."
            panel.beginSheetModal(for: window) { r in
                guard r == .OK, let u = panel.url else { return }
                do {
                    try page.write(to: u, atomically: true, encoding: .utf8)
                    NSWorkspace.shared.activateFileViewerSelecting([u])
                } catch { NSSound.beep() }
            }
        }
    }

    @objc func copyAsHTML(_ sender: Any?) {
        currentHTML { [weak self] html, _ in self?.copy(html) }
    }

    private func copy(_ html: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(html, forType: .html)
        if let a = Self.attributed(html),
           let rtf = a.rtf(from: NSRange(location: 0, length: a.length), documentAttributes: [:]) {
            pb.setData(rtf, forType: .rtf)
        }
        pb.setString(editor.storage.string, forType: .string)
    }

    @objc func toggleFocusMode(_ sender: Any?) {
        editor.textView.focusMode.toggle()
        UserDefaults.standard.set(editor.textView.focusMode, forKey: "focusMode")
    }

    @objc func toggleTypewriter(_ sender: Any?) {
        editor.textView.typewriter.toggle()
        UserDefaults.standard.set(editor.textView.typewriter, forKey: "typewriter")
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(goBack(_:)): return !back.isEmpty
        case #selector(goForward(_:)): return !forward.isEmpty
        case #selector(renameCurrent(_:)), #selector(trashCurrent(_:)): return editor.url != nil
        case #selector(toggleSyntax(_:)):
            item.state = editor.livePreview ? .off : .on
            return editor.url != nil
        case #selector(togglePin(_:)):
            guard let u = editor.url else { return false }
            item.title = Pins.list(for: vault).contains(u) ? "Unpin Note" : "Pin Note"
            return true
        case #selector(jumpToHeading(_:)), #selector(printNote(_:)), #selector(exportHTML(_:)), #selector(copyAsHTML(_:)), #selector(publishWebPage(_:)):
            return editor.url != nil
        case #selector(toggleFocusMode(_:)):
            item.state = editor.textView.focusMode ? .on : .off
            return true
        case #selector(toggleTypewriter(_:)):
            item.state = editor.textView.typewriter ? .on : .off
            return true
        case #selector(toggleBacklinks(_:)):
            item.state = paneShowing(.backlinks) ? .on : .off
            return true
        case #selector(showGraph(_:)):
            item.state = paneShowing(.graph) ? .on : .off
            return true
        case #selector(toggleOutline(_:)):
            item.state = paneShowing(.outline) ? .on : .off
            return true
        case #selector(toggleProperties(_:)):
            item.state = paneShowing(.properties) ? .on : .off
            return editor.url != nil
        default: return true
        }
    }

    // MARK: Window

    func windowWillClose(_ notification: Notification) {
        editor.saveNow()
        onClose?(self)
    }
    func windowDidBecomeKey(_ notification: Notification) { onBecameKey?(self) }
    func windowDidResignKey(_ notification: Notification) { editor.saveNow() }

    // MARK: Toolbar

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        if #available(macOS 14.0, *) {
            return [.sidebarButton, .sidebarTrackingSeparator, .tabs, .actions, .inspectorTrackingSeparator, .panes]
        }
        return [.sidebarButton, .sidebarTrackingSeparator, .tabs, .actions, .panes]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar) + [.backlinks, .space, .flexibleSpace]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        func button(_ symbol: String, _ label: String, _ action: Selector) -> NSToolbarItem {
            let item = NSToolbarItem(itemIdentifier: id)
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
            item.label = label
            item.toolTip = label
            item.action = action
            item.target = self
            item.isBordered = false
            return item
        }
        switch id {
        case .sidebarButton:
            let item = NSToolbarItem(itemIdentifier: id)
            let b = HoverButton("sidebar.left", "Sidebar (⌃⌘S)", target: nil, action: #selector(NSSplitViewController.toggleSidebar(_:)))
            b.widthAnchor.constraint(equalToConstant: 30).isActive = true
            b.heightAnchor.constraint(equalToConstant: 28).isActive = true
            item.view = b
            item.isBordered = false
            item.label = "Sidebar"
            return item
        case .tabs:
            // The open notes live in the title bar, Safari-style; the strip takes whatever width is free.
            let item = NSToolbarItem(itemIdentifier: id)
            let strip = editor.tabStrip
            strip.translatesAutoresizingMaskIntoConstraints = false
            strip.heightAnchor.constraint(equalToConstant: TabStrip.height).isActive = true
            strip.widthAnchor.constraint(greaterThanOrEqualToConstant: 160).isActive = true
            let wide = strip.widthAnchor.constraint(equalToConstant: 4000)
            wide.priority = .init(1)
            wide.isActive = true
            item.view = strip
            item.isBordered = false
            item.label = "Tabs"
            item.visibilityPriority = .high
            return item
        case .panes:
            // The side panel's switcher, in line with the tabs, over the panel itself.
            let item = NSToolbarItem(itemIdentifier: id)
            let track = inspector.switcher
            _ = inspector.view
            track.translatesAutoresizingMaskIntoConstraints = false
            item.view = track
            item.isBordered = false
            item.label = "Panels"
            panesItem = item
            showPanes(!inspectorItem.isCollapsed)
            return item
        case .actions:
            let item = NSToolbarItem(itemIdentifier: id)
            let panel = HoverButton("sidebar.right", "Side Panel (⌥⌘0)", target: self, action: #selector(toggleInspector(_:)))
            panel.isOn = Self.inspectorWanted
            inspectorButton = panel
            let buttons = [HoverButton("magnifyingglass", "Quick Open (⌘O)", target: self, action: #selector(quickOpen(_:))),
                           HoverButton("square.and.pencil", "New Note (⌘N)", target: self, action: #selector(newNote(_:))),
                           panel]
            let stack = NSStackView(views: buttons)
            stack.spacing = 4
            stack.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 10)
            for b in buttons {
                b.widthAnchor.constraint(equalToConstant: 32).isActive = true
                b.heightAnchor.constraint(equalToConstant: 32).isActive = true
            }
            item.view = stack
            item.isBordered = false
            item.label = "Actions"
            return item
        case .newNote: return button("square.and.pencil", "New Note", #selector(newNote(_:)))
        case .search: return button("magnifyingglass", "Quick Open (⌘O)", #selector(quickOpen(_:)))
        case .backlinks: return button("link", "Backlinks (⇧⌘B)", #selector(toggleBacklinks(_:)))
        default: return nil
        }
    }
}
