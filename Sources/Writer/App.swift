import AppKit

@main
enum WriterApp {
    static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var windowController: MainWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.build()
        DispatchQueue.global(qos: .userInitiated).async { MarkdownHighlighter.warmUp() }
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.windowController?.saveNow()
        }
        if let path = UserDefaults.standard.string(forKey: "vaultPath"),
           FileManager.default.fileExists(atPath: path) {
            open(vault: URL(fileURLWithPath: path, isDirectory: true))
        } else {
            firstRun()
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        windowController?.saveNow()
        return .terminateNow
    }

    private func firstRun() {
        let alert = NSAlert()
        alert.messageText = "Welcome to Writer"
        alert.informativeText = "Writer keeps your notes as plain Markdown files in a folder (a “vault”). Pick an existing folder — an Obsidian vault works too — or start a new one in Documents."
        alert.addButton(withTitle: "Create ~/Documents/Notes")
        alert.addButton(withTitle: "Open Folder…")
        alert.addButton(withTitle: "Quit")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/Notes", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let welcome = dir.appendingPathComponent("Welcome.md")
            if !FileManager.default.fileExists(atPath: welcome.path) {
                try? MainMenu.welcomeNote.write(to: welcome, atomically: true, encoding: .utf8)
            }
            open(vault: dir)
        case .alertSecondButtonReturn:
            if !chooseVault() { firstRun() }
        default:
            NSApp.terminate(nil)
        }
    }

    @discardableResult
    private func chooseVault() -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Open Vault"
        panel.message = "Choose a folder of Markdown notes"
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        open(vault: url)
        return true
    }

    @objc func openVaultPanel(_ sender: Any?) { chooseVault() }

    private func open(vault url: URL) {
        windowController?.saveNow()
        windowController?.close()
        UserDefaults.standard.set(url.path, forKey: "vaultPath")
        let wc = MainWindowController(vault: Vault(root: url))
        windowController = wc
        wc.showWindow(nil)
    }
}

enum MainMenu {
    static func build() -> NSMenu {
        let main = NSMenu()

        func item(_ title: String, _ action: Selector?, _ key: String = "",
                  _ mods: NSEvent.ModifierFlags = .command, tag: Int = 0) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            i.tag = tag
            return i
        }
        @discardableResult
        func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let m = NSMenu(title: title)
            items.forEach(m.addItem)
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            holder.submenu = m
            main.addItem(holder)
            return m
        }

        submenu("Writer", [
            item("About Writer", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            item("Hide Writer", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item("Quit Writer", #selector(NSApplication.terminate(_:)), "q"),
        ])

        submenu("File", [
            item("New Note…", #selector(MainWindowController.newNote(_:)), "n"),
            item("New Folder…", #selector(MainWindowController.newFolder(_:)), "n", [.command, .shift]),
            item("Today’s Note", #selector(MainWindowController.openToday(_:)), "d"),
            .separator(),
            item("Quick Open…", #selector(MainWindowController.quickOpen(_:)), "o"),
            item("Search All Notes…", #selector(MainWindowController.searchVault(_:)), "f", [.command, .shift]),
            .separator(),
            item("Rename Note…", #selector(MainWindowController.renameCurrent(_:)), "r", [.command, .shift]),
            item("Reveal in Finder", #selector(MainWindowController.revealCurrent(_:)), "r", [.command, .option]),
            item("Move Note to Trash…", #selector(MainWindowController.trashCurrent(_:)), "\u{8}", .command),
            .separator(),
            item("Open Vault…", #selector(AppDelegate.openVaultPanel(_:)), "o", [.command, .shift]),
            item("Close Window", #selector(NSWindow.performClose(_:)), "w"),
        ])

        let find = NSMenu(title: "Find")
        [
            item("Find…", #selector(NSResponder.performTextFinderAction(_:)), "f", tag: NSTextFinder.Action.showFindInterface.rawValue),
            item("Find and Replace…", #selector(NSResponder.performTextFinderAction(_:)), "f", [.command, .option], tag: NSTextFinder.Action.showReplaceInterface.rawValue),
            item("Find Next", #selector(NSResponder.performTextFinderAction(_:)), "g", tag: NSTextFinder.Action.nextMatch.rawValue),
            item("Find Previous", #selector(NSResponder.performTextFinderAction(_:)), "g", [.command, .shift], tag: NSTextFinder.Action.previousMatch.rawValue),
            item("Use Selection for Find", #selector(NSResponder.performTextFinderAction(_:)), "e", tag: NSTextFinder.Action.setSearchString.rawValue),
        ].forEach(find.addItem)
        let findHolder = NSMenuItem(title: "Find", action: nil, keyEquivalent: "")
        findHolder.submenu = find

        submenu("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
            .separator(),
            findHolder,
        ])

        submenu("Format", [
            item("Bold", #selector(EditorTextView.toggleBold(_:)), "b"),
            item("Italic", #selector(EditorTextView.toggleItalic(_:)), "i"),
            item("Strikethrough", #selector(EditorTextView.toggleStrikethrough(_:)), "x", [.command, .shift]),
            item("Highlight", #selector(EditorTextView.toggleHighlight(_:)), "h", [.command, .shift]),
            item("Inline Code", #selector(EditorTextView.toggleInlineCode(_:)), "c", [.command, .shift]),
            .separator(),
            item("Cycle Heading", #selector(EditorTextView.cycleHeading(_:)), "t", [.command, .option]),
            item("Toggle Checkbox", #selector(EditorTextView.toggleCheckbox(_:)), "\r"),
            item("Insert Link", #selector(EditorTextView.insertWikiLink(_:)), "k"),
            .separator(),
            item("Move Line Up", #selector(EditorTextView.moveLineUp(_:)), String(UnicodeScalar(NSUpArrowFunctionKey)!), [.command, .option]),
            item("Move Line Down", #selector(EditorTextView.moveLineDown(_:)), String(UnicodeScalar(NSDownArrowFunctionKey)!), [.command, .option]),
        ])

        submenu("View", [
            item("Toggle Sidebar", #selector(NSSplitViewController.toggleSidebar(_:)), "s", [.command, .control]),
            item("Show Markdown Syntax", #selector(MainWindowController.toggleSyntax(_:)), "/"),
            item("Focus Mode", #selector(MainWindowController.toggleFocusMode(_:)), "l", [.command, .shift]),
            item("Typewriter Scrolling", #selector(MainWindowController.toggleTypewriter(_:)), "t", [.command, .shift]),
            item("Show Backlinks", #selector(MainWindowController.toggleBacklinks(_:)), "b", [.command, .shift]),
            .separator(),
            item("Back", #selector(MainWindowController.goBack(_:)), "["),
            item("Forward", #selector(MainWindowController.goForward(_:)), "]"),
            .separator(),
            item("Bigger", #selector(MainWindowController.biggerText(_:)), "="),
            item("Smaller", #selector(MainWindowController.smallerText(_:)), "-"),
            item("Actual Size", #selector(MainWindowController.actualSizeText(_:)), "0"),
            .separator(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])

        let window = submenu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))),
        ])
        NSApp.windowsMenu = window
        return main
    }

    static let welcomeNote = """
    # Welcome to Writer

    Writer is a tiny, native Markdown notebook. Every note is a plain `.md` file in this folder.

    ## Basics
    - **⌘O** — find a note, or type a new name to create it
    - **⇧⌘F** — search inside every note
    - **⌘D** — today’s daily note
    - Type `[[` to link to another note, then **⌘-click** the link to follow it
    - **⇧⌘B** — show notes that link here (backlinks)
    - **⌘[ / ⌘]** — back / forward

    ## Formatting
    **bold**, *italic*, ~~strike~~, ==highlight==, `code`, #tags

    - [ ] Press ⌘↩ to toggle a checkbox
    - [x] Lists continue when you press Return

    > Your notes are just files. Sync them, version them, open them anywhere.

    Try it: [[Ideas]]
    """
}
