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
    @objc func showSettings(_ sender: Any?) { SettingsWindowController.shared.present() }
    @objc func openRecentVault(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        guard FileManager.default.fileExists(atPath: path) else {
            RecentVaults.shared.remove(path); NSSound.beep(); return
        }
        open(vault: URL(fileURLWithPath: path, isDirectory: true))
    }

    private func open(vault url: URL) {
        windowController?.saveNow()
        windowController?.close()
        UserDefaults.standard.set(url.path, forKey: "vaultPath")
        RecentVaults.shared.add(url.path)
        QuickCapture.shared.vaultRoot = url
        QuickCapture.shared.update()
        let wc = MainWindowController(vault: Vault(root: url))
        windowController = wc
        wc.showWindow(nil)
    }
}
