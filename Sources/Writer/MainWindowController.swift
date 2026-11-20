import UniformTypeIdentifiers
import AppKit

private extension NSToolbarItem.Identifier {
    static let newNote = Self("newNote")
    static let search = Self("search")
    static let backlinks = Self("backlinks")
}

final class MainWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSMenuItemValidation {
    let vault: Vault
    let sidebar = SidebarViewController()
    let editor: EditorViewController
    let backlinks = BacklinksViewController()
    private let split = NSSplitViewController()
    private var backlinksItem: NSSplitViewItem!
    private(set) var recent: [URL] = []
    private var back: [URL] = []
    private var forward: [URL] = []
    private(set) lazy var switcher = QuickSwitcher(controller: self)
    private var backlinkWork: DispatchWorkItem?

    /// Called when the window closes, so the app can forget it.
    var onClose: ((MainWindowController) -> Void)?
    var onBecameKey: ((MainWindowController) -> Void)?

    private var lastNoteKey: String { "lastNote:" + vault.root.path }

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
        backlinksItem = NSSplitViewItem(inspectorWithViewController: backlinks)
        backlinksItem.minimumThickness = 200
        backlinksItem.maximumThickness = 420
        backlinksItem.canCollapse = true
        backlinksItem.isCollapsed = !UserDefaults.standard.bool(forKey: "showBacklinks")
        [sidebarItem, editorItem, backlinksItem].forEach(split.addSplitViewItem)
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
        if firstRun {
            w.layoutIfNeeded()
            split.splitView.setPosition(250, ofDividerAt: 0)
        }
        editor.textView.noteNames = { [weak self] in self?.vault.titles ?? [] }
        editor.textView.onFollowLink = { [weak self] in self?.followLink($0) }
        editor.onSaved = { [weak self] in self?.updateTitle() }
        editor.onClosed = { [weak self] in self?.updateTitle(); self?.backlinks.show([], linkingTo: "") }
        backlinks.onOpen = { [weak self] url, range in self?.open(url, reveal: range) }
        vault.onChange = { [weak self] structural in self?.vaultChanged(structural) }

        sidebar.reload()
        if let last = UserDefaults.standard.string(forKey: lastNoteKey), vault.contains(URL(fileURLWithPath: last)) {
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

    func open(_ url: URL, reveal range: NSRange? = nil, recordHistory: Bool = true) {
        let url = vault.fileURL(url.path)
        let previous = editor.url
        guard editor.open(url) else { return }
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
        refreshBacklinks(delay: 0)
        UserDefaults.standard.set(url.path, forKey: lastNoteKey)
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
        if structural { sidebar.reload() }
        editor.reloadFromDiskIfNeeded()
        updateTitle()
        refreshBacklinks(delay: 0.8)
    }

    private func refreshBacklinks(delay: TimeInterval) {
        backlinkWork?.cancel()
        guard !backlinksItem.isCollapsed, let url = editor.url else { return }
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
            guard let self else { return }
            self.editor.saveNow()
            do {
                let dest = try self.vault.rename(url, to: name)
                if !isDir, self.vault.title(dest) != current {
                    self.vault.updateLinks(from: current, to: self.vault.title(dest))
                }
                self.didMove(url, to: dest)
            } catch {
                self.presentError(error)
            }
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
                if let cur = self.editor.url, cur.path == url.path || cur.path.hasPrefix(url.path + "/") {
                    self.editor.close()
                }
                self.vault.rescan()
                self.sidebar.reload()
                self.updateTitle()
            } catch {
                self.presentError(error)
            }
        }
    }

    // MARK: Menu actions

    private var currentFolder: URL { editor.url?.deletingLastPathComponent() ?? vault.root }

    @objc func newNote(_ sender: Any?) { promptNewNote(in: currentFolder) }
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
            let long = DateFormatter()
            long.dateStyle = .full
            body = t.replacingOccurrences(of: "{{date}}", with: name)
                .replacingOccurrences(of: "{{title}}", with: name)
                .replacingOccurrences(of: "{{longdate}}", with: long.string(from: Date()))
        }
        guard let u = vault.createNote(named: name, in: folder, contents: body) else { NSSound.beep(); return }
        sidebar.reload()
        open(u)
    }

    private var graphIfLoaded: GraphWindowController?
    @objc func showGraph(_ sender: Any?) {
        let g = graphIfLoaded ?? GraphWindowController(controller: self)
        graphIfLoaded = g
        g.present()
    }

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

    @objc func toggleBacklinks(_ sender: Any?) {
        let show = backlinksItem.isCollapsed
        backlinksItem.animator().isCollapsed = !show
        UserDefaults.standard.set(show, forKey: "showBacklinks")
        if show { refreshBacklinks(delay: 0) }
    }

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
        case #selector(jumpToHeading(_:)), #selector(printNote(_:)), #selector(exportHTML(_:)), #selector(copyAsHTML(_:)):
            return editor.url != nil
        case #selector(toggleFocusMode(_:)):
            item.state = editor.textView.focusMode ? .on : .off
            return true
        case #selector(toggleTypewriter(_:)):
            item.state = editor.textView.typewriter ? .on : .off
            return true
        case #selector(toggleBacklinks(_:)):
            item.title = backlinksItem.isCollapsed ? "Show Backlinks" : "Hide Backlinks"
            return true
        default: return true
        }
    }

    // MARK: Window

    func windowWillClose(_ notification: Notification) {
        editor.saveNow()
        graphIfLoaded?.close()
        onClose?(self)
    }
    func windowDidBecomeKey(_ notification: Notification) { onBecameKey?(self) }
    func windowDidResignKey(_ notification: Notification) { editor.saveNow() }

    // MARK: Toolbar

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, .sidebarTrackingSeparator, .flexibleSpace, .search, .newNote]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar) + [.backlinks, .space]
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
        case .newNote: return button("square.and.pencil", "New Note", #selector(newNote(_:)))
        case .search: return button("magnifyingglass", "Quick Open (⌘O)", #selector(quickOpen(_:)))
        case .backlinks: return button("link", "Backlinks (⇧⌘B)", #selector(toggleBacklinks(_:)))
        default: return nil
        }
    }
}
