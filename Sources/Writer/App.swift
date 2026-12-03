import AppKit

@main
enum WriterApp {
    static let delegate = AppDelegate()

    static func main() {
        Migration.moveSettings()
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// One window per open vault.
    private var controllers: [MainWindowController] = []
    private var windowController: MainWindowController? {
        (NSApp.keyWindow?.windowController as? MainWindowController) ?? controllers.last
    }
    private var terminating = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        Palette.applyMode()
        NSApp.mainMenu = MainMenu.build()
        VaultWindowsMenu.shared.titles = { [weak self] in self?.openVaultTitles ?? [] }
        VaultWindowsMenu.shared.key = { [weak self] in self?.keyVaultIndex }
        DispatchQueue.global(qos: .userInitiated).async { MarkdownHighlighter.warmUp() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { Updater.shared.checkInBackgroundIfDue() }
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.controllers.forEach { $0.saveNow() }
        }
        // Reopen every vault that was open last time, each in its own window.
        let saved = (UserDefaults.standard.stringArray(forKey: "openVaults") ?? [UserDefaults.standard.string(forKey: "vaultPath")].compactMap { $0 })
            .filter { FileManager.default.fileExists(atPath: $0) }
        if !saved.isEmpty {
            for p in saved { open(vault: URL(fileURLWithPath: p, isDirectory: true)) }
            controllers.first?.window?.makeKeyAndOrderFront(nil)
        } else {
            firstRun()
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        terminating = true
        controllers.forEach { $0.saveNow() }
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
    @objc func newWindow(_ sender: Any?) { chooseVault() }
    /// Window ▸ vault list (⌃1…⌃9).
    @objc func focusVault(_ sender: NSMenuItem) {
        let i = sender.tag - VaultWindowsMenu.firstItemTag
        guard controllers.indices.contains(i) else { return }
        controllers[i].window?.makeKeyAndOrderFront(nil)
    }
    var openVaultTitles: [String] { controllers.map { $0.vault.root.lastPathComponent } }
    var keyVaultIndex: Int? { controllers.firstIndex { $0.window?.isKeyWindow == true } }
    private func vaultsChanged() {
        saveOpenVaults()
        for (i, c) in controllers.enumerated() {
            let name = c.vault.root.lastPathComponent
            c.vaultLabel = controllers.count > 1 && i < 9 ? "\(name)  ⌃\(i + 1)" : name
        }
        if let m = NSApp.windowsMenu { VaultWindowsMenu.shared.rebuild(m, titles: openVaultTitles, key: keyVaultIndex) }
    }
    @objc func showSettings(_ sender: Any?) { SettingsWindowController.shared.present() }
    @objc func openRecentVault(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        guard FileManager.default.fileExists(atPath: path) else {
            RecentVaults.shared.remove(path); NSSound.beep(); return
        }
        open(vault: URL(fileURLWithPath: path, isDirectory: true))
    }

    /// Opens `url` in its own window, or brings its window forward if it is already open.
    private func open(vault url: URL) {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        if let existing = controllers.first(where: { $0.vault.root.standardizedFileURL.resolvingSymlinksInPath().path == path }) {
            existing.window?.makeKeyAndOrderFront(nil)
            return
        }
        UserDefaults.standard.set(url.path, forKey: "vaultPath")
        RecentVaults.shared.add(url.path)
        // The first window keeps the classic frame name; others remember their place per vault.
        let usedMain = controllers.contains { $0.window?.frameAutosaveName == "WriterMainWindow" }
        let wc = MainWindowController(vault: Vault(root: url),
                                      autosaveName: usedMain ? "WriterVault " + url.path : "WriterMainWindow",
                                      cascadeFrom: usedMain ? windowController?.window : nil)
        wc.onClose = { [weak self] c in self?.closed(c) }
        wc.onBecameKey = { c in
            QuickCapture.shared.vaultRoot = c.vault.root
            UserDefaults.standard.set(c.vault.root.path, forKey: "vaultPath")
        }
        controllers.append(wc)
        vaultsChanged()
        QuickCapture.shared.vaultRoot = url
        QuickCapture.shared.update()
        wc.showWindow(nil)
    }

    private func closed(_ c: MainWindowController) {
        // Quitting closes every window; keep the list so they all come back next time.
        guard !terminating else { return }
        // Closing the last window quits the app, and that vault should reopen.
        guard controllers.count > 1 else { return }
        controllers.removeAll { $0 === c }
        vaultsChanged()
    }

    private func saveOpenVaults() {
        UserDefaults.standard.set(controllers.map { $0.vault.root.path }, forKey: "openVaults")
    }
}
