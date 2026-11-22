import AppKit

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
        /// A second shortcut for a command: works from the keyboard, not listed in the menu.
        func hidden(_ i: NSMenuItem) -> NSMenuItem {
            i.isHidden = true
            i.allowsKeyEquivalentWhenHidden = true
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

        let recentVaults = NSMenuItem(title: "Open Recent Vault", action: nil, keyEquivalent: "")
        recentVaults.submenu = NSMenu(title: "Open Recent Vault")
        recentVaults.submenu?.delegate = RecentVaults.shared

        submenu("Writer", [
            item("About Writer", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            {
                let i = item("Check for Updates…", #selector(Updater.checkNow(_:)))
                i.target = Updater.shared
                return i
            }(),
            .separator(),
            item("Settings…", Selector(("showSettings:")), ","),
            .separator(),
            item("Hide Writer", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item("Quit Writer", #selector(NSApplication.terminate(_:)), "q"),
        ])

        submenu("File", [
            item("New Note…", #selector(MainWindowController.newNote(_:)), "n"),
            item("New Note from Template…", #selector(MainWindowController.newNoteFromTemplate(_:)), "n", [.command, .option]),
            item("New Folder…", #selector(MainWindowController.newFolder(_:)), "n", [.command, .shift]),
            item("Today’s Note", #selector(MainWindowController.openToday(_:)), "d"),
            item("Random Note", #selector(MainWindowController.openRandomNote(_:)), "r", [.command, .option, .shift]),
            .separator(),
            item("Quick Open…", #selector(MainWindowController.quickOpen(_:)), "o"),
            item("Search All Notes…", #selector(MainWindowController.searchVault(_:)), "f", [.command, .shift]),
            item("Jump to Heading…", #selector(MainWindowController.jumpToHeading(_:)), "j", [.command, .shift]),
            item("Command Palette…", #selector(MainWindowController.commandPalette(_:)), "p", [.command, .shift]),
            .separator(),
            item("Pin Note", #selector(MainWindowController.togglePin(_:)), "p", [.command, .option]),
            item("Rename Note…", #selector(MainWindowController.renameCurrent(_:)), "r", [.command, .shift]),
            item("Reveal in Finder", #selector(MainWindowController.revealCurrent(_:)), "r", [.command, .option]),
            item("Move Note to Trash…", #selector(MainWindowController.trashCurrent(_:)), "\u{8}", .command),
            .separator(),
            item("Export as HTML…", #selector(MainWindowController.exportHTML(_:)), "e", [.command, .shift]),
            item("Publish as Web Page…", #selector(MainWindowController.publishWebPage(_:)), "e", [.command, .shift, .option]),
            item("Copy as HTML", #selector(MainWindowController.copyAsHTML(_:)), "c", [.command, .option]),
            item("Print…", #selector(MainWindowController.printNote(_:)), "p"),
            .separator(),
            item("Open Vault in New Window…", Selector(("openVaultPanel:")), "o", [.command, .shift]),
            recentVaults,
            item("New Tab", #selector(MainWindowController.newTab(_:)), "t"),
            item("Close Tab", #selector(MainWindowController.closeTabOrWindow(_:)), "w"),
            item("Close Window", #selector(NSWindow.performClose(_:)), "w", [.command, .shift]),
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
            .separator(),
            item("Fold Section", #selector(MainWindowController.foldSection(_:)), "[", [.command, .option]),
            item("Unfold Section", #selector(MainWindowController.unfoldSection(_:)), "]", [.command, .option]),
            item("Fold All Headings", #selector(MainWindowController.foldAll(_:)), "[", [.command, .option, .shift]),
            item("Unfold All", #selector(MainWindowController.unfoldAll(_:)), "]", [.command, .option, .shift]),
            .separator(),
            item("Toggle Checkbox", #selector(EditorTextView.toggleCheckbox(_:)), "\r"),
            item("Insert Link", #selector(EditorTextView.insertWikiLink(_:)), "k"),
            .separator(),
            item("Move Line Up", #selector(EditorTextView.moveLineUp(_:)), String(UnicodeScalar(NSUpArrowFunctionKey)!), [.command, .option]),
            item("Move Line Down", #selector(EditorTextView.moveLineDown(_:)), String(UnicodeScalar(NSDownArrowFunctionKey)!), [.command, .option]),
        ])

        submenu("View", [
            item("Toggle Sidebar", #selector(NSSplitViewController.toggleSidebar(_:)), "s", [.command, .control]),
            item("Toggle Side Panel", #selector(MainWindowController.toggleInspector(_:)), "0", [.command, .option]),
            item("Show Markdown Syntax", #selector(MainWindowController.toggleSyntax(_:)), "/"),
            item("Focus Mode", #selector(MainWindowController.toggleFocusMode(_:)), "l", [.command, .shift]),
            item("Typewriter Scrolling", #selector(MainWindowController.toggleTypewriter(_:)), "t", [.command, .shift]),
            item("Backlinks", #selector(MainWindowController.toggleBacklinks(_:)), "b", [.command, .shift]),
            item("Outline", #selector(MainWindowController.toggleOutline(_:)), "o", [.command, .option]),
            item("Graph", #selector(MainWindowController.showGraph(_:)), "g", [.command, .shift]),
            item("Properties", #selector(MainWindowController.toggleProperties(_:)), "i", [.command, .option]),
            .separator(),
            item("Next Tab", #selector(MainWindowController.nextTab(_:)), "]", [.command, .shift]),
            item("Previous Tab", #selector(MainWindowController.previousTab(_:)), "[", [.command, .shift]),
            hidden(item("Next Tab", #selector(MainWindowController.nextTab(_:)), "\t", [.control])),
            hidden(item("Previous Tab", #selector(MainWindowController.previousTab(_:)), "\t", [.control, .shift])),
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
            .separator(),
        ])
        // Open vaults, ⌃1…⌃9, refreshed each time the menu opens.
        window.delegate = VaultWindowsMenu.shared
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

/// Lists the open vaults at the end of the Window menu, with ⌃1…⌃9 to jump between them.
final class VaultWindowsMenu: NSObject, NSMenuDelegate {
    static let shared = VaultWindowsMenu()
    private let tagBase = 9100
    static let firstItemTag = 9101
    var titles: () -> [String] = { [] }
    var key: () -> Int? = { nil }

    /// Ticks the frontmost vault each time the menu opens.
    func menuNeedsUpdate(_ menu: NSMenu) {
        let k = key()
        for item in menu.items where item.tag >= Self.firstItemTag && item.tag < tagBase + 99 {
            item.state = item.tag - Self.firstItemTag == k ? .on : .off
        }
    }

    /// Rebuilt whenever a vault window opens or closes, so ⌃1…⌃9 always work.
    func rebuild(_ menu: NSMenu, titles: [String], key: Int?) {
        menu.items.filter { $0.tag >= tagBase }.forEach(menu.removeItem)
        guard titles.count > 1 else { return }
        let header = NSMenuItem(title: "Vaults", action: nil, keyEquivalent: "")
        header.tag = tagBase
        header.isEnabled = false
        let at = (menu.items.firstIndex { $0.isSeparatorItem } ?? menu.items.count - 1) + 1
        menu.insertItem(header, at: at)
        for (i, t) in titles.enumerated() {
            let item = NSMenuItem(title: t, action: Selector(("focusVault:")), keyEquivalent: i < 9 ? "\(i + 1)" : "")
            item.keyEquivalentModifierMask = .control
            item.tag = tagBase + 1 + i
            item.state = i == key ? .on : .off
            menu.insertItem(item, at: at + 1 + i)
        }
        let sep = NSMenuItem.separator()
        sep.tag = tagBase + 99
        menu.insertItem(sep, at: at + 1 + titles.count)
    }
}
