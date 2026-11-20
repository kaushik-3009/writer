import AppKit

extension Notification.Name {
    static let writerSettingsChanged = Notification.Name("WriterSettingsChanged")
}

/// User preferences, stored in UserDefaults.
enum Settings {
    enum FontDesign: String, CaseIterable {
        case system, serif, rounded, mono
        var title: String {
            switch self {
            case .system: return "San Francisco"
            case .serif: return "New York (serif)"
            case .rounded: return "SF Rounded"
            case .mono: return "SF Mono"
            }
        }
        var design: NSFontDescriptor.SystemDesign {
            switch self {
            case .system: return .default
            case .serif: return .serif
            case .rounded: return .rounded
            case .mono: return .monospaced
            }
        }
    }

    enum Spacing: String, CaseIterable {
        case compact, comfortable, relaxed
        var title: String { rawValue.capitalized }
        /// Extra space between lines, as a fraction of the font size.
        var factor: CGFloat { self == .compact ? 0.25 : self == .comfortable ? 0.42 : 0.62 }
    }

    enum Width: String, CaseIterable {
        case narrow, medium, wide, full
        var title: String { rawValue.capitalized }
        var points: CGFloat { self == .narrow ? 580 : self == .medium ? 700 : self == .wide ? 860 : 100_000 }
    }

    private static let d = UserDefaults.standard

    static var fontDesign: FontDesign {
        get { FontDesign(rawValue: d.string(forKey: "fontDesign") ?? "") ?? .system }
        set { d.set(newValue.rawValue, forKey: "fontDesign"); changed() }
    }
    static var spacing: Spacing {
        get { Spacing(rawValue: d.string(forKey: "lineSpacing") ?? "") ?? .comfortable }
        set { d.set(newValue.rawValue, forKey: "lineSpacing"); changed() }
    }
    static var width: Width {
        get { Width(rawValue: d.string(forKey: "textWidth") ?? "") ?? .medium }
        set { d.set(newValue.rawValue, forKey: "textWidth"); changed() }
    }
    /// Curly quotes and em dashes as you type. Off by default: Markdown and code want straight quotes.
    static var smartTypography: Bool {
        get { d.bool(forKey: "smartTypography") }
        set { d.set(newValue, forKey: "smartTypography"); changed() }
    }
    static var spellCheck: Bool {
        get { d.object(forKey: "spellCheck") as? Bool ?? true }
        set { d.set(newValue, forKey: "spellCheck"); changed() }
    }
    /// Folder (relative to the vault) for daily notes.
    static var dailyFolder: String {
        get { d.string(forKey: "dailyFolder") ?? "Journal" }
        set { d.set(newValue, forKey: "dailyFolder"); changed() }
    }
    /// Note used as the template for new daily notes, relative to the vault.
    static var dailyTemplate: String {
        get { d.string(forKey: "dailyTemplate") ?? "Templates/Daily.md" }
        set { d.set(newValue, forKey: "dailyTemplate"); changed() }
    }

    static func changed() { NotificationCenter.default.post(name: .writerSettingsChanged, object: nil) }

    /// The body font at `size` in the chosen design.
    static func font(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        guard fontDesign != .system, let desc = base.fontDescriptor.withDesign(fontDesign.design) else { return base }
        return NSFont(descriptor: desc, size: size) ?? base
    }
}

/// Writer ▸ Settings… (⌘,): a small form; every change applies immediately.
final class SettingsWindowController: NSWindowController, NSTextFieldDelegate {
    static let shared = SettingsWindowController()

    private let font = NSPopUpButton()
    private let spacing = NSPopUpButton()
    private let width = NSPopUpButton()
    private let spell = NSButton(checkboxWithTitle: "Check spelling while typing", target: nil, action: nil)
    private let smart = NSButton(checkboxWithTitle: "Smart quotes and dashes", target: nil, action: nil)
    private let capture = NSButton(checkboxWithTitle: "Quick capture with ⌃⌥N from any app (to Inbox)", target: nil, action: nil)
    private let preview = NSButton(checkboxWithTitle: "Hide Markdown syntax away from the cursor", target: nil, action: nil)
    private let daily = NSTextField()
    private let template = NSTextField()
    private let mode = NSPopUpButton()
    private let theme = NSPopUpButton()
    private let accent = AccentPicker()
    private let translucent = NSButton(checkboxWithTitle: "Translucent sidebar and panels", target: nil, action: nil)
    private let updates = NSButton(checkboxWithTitle: "Check for updates once a day", target: nil, action: nil)
    private let vim = NSButton(checkboxWithTitle: "Vim keys (Esc for normal mode, i to type)", target: nil, action: nil)

    private init() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 300),
                         styleMask: [.titled, .closable], backing: .buffered, defer: true)
        w.title = "Settings"
        w.isReleasedWhenClosed = false
        super.init(window: w)

        for (b, cases) in [(mode, Palette.Mode.allCases.map(\.title)),
                           (theme, Palette.Theme.allCases.map(\.title)),
                           (font, Settings.FontDesign.allCases.map(\.title)),
                           (spacing, Settings.Spacing.allCases.map(\.title)),
                           (width, Settings.Width.allCases.map(\.title))] {
            b.addItems(withTitles: cases)
            b.target = self
            b.action = #selector(changed(_:))
        }
        for c in [spell, preview, smart, capture, translucent, updates, vim] { c.target = self; c.action = #selector(changed(_:)) }
        for f in [daily, template] {
            f.delegate = self
            f.widthAnchor.constraint(equalToConstant: 200).isActive = true
        }
        daily.placeholderString = "Journal"
        template.placeholderString = "Templates/Daily.md"

        func label(_ s: String) -> NSTextField {
            let l = NSTextField(labelWithString: s)
            l.alignment = .right
            return l
        }
        accent.onPick = { Palette.accentChoice = $0 }
        let grid = NSGridView(views: [
            [label("Appearance:"), mode],
            [label("Theme:"), theme],
            [label("Accent:"), accent],
            [NSGridCell.emptyContentView, translucent],
            [label("Font:"), font],
            [label("Line spacing:"), spacing],
            [label("Text width:"), width],
            [NSGridCell.emptyContentView, preview],
            [NSGridCell.emptyContentView, spell],
            [NSGridCell.emptyContentView, smart],
            [NSGridCell.emptyContentView, vim],
            [NSGridCell.emptyContentView, capture],
            [NSGridCell.emptyContentView, updates],
            [label("Daily notes folder:"), daily],
            [label("Daily note template:"), template],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 10
        grid.columnSpacing = 10
        grid.row(at: 4).topPadding = 14
        grid.row(at: 13).topPadding = 14
        grid.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        root.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: root.topAnchor, constant: 24),
            grid.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -24),
            grid.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 28),
            grid.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -28),
        ])
        w.contentView = root
        let fit = grid.fittingSize
        w.setContentSize(NSSize(width: fit.width + 56, height: fit.height + 48))
    }
    required init?(coder: NSCoder) { fatalError() }

    func present() {
        mode.selectItem(at: Palette.Mode.allCases.firstIndex(of: Palette.mode) ?? 0)
        theme.selectItem(at: Palette.Theme.allCases.firstIndex(of: Palette.theme) ?? 0)
        accent.selected = Palette.accentChoice
        translucent.state = Palette.translucent ? .on : .off
        updates.state = Updater.shared.automatic ? .on : .off
        vim.state = Vim.enabled ? .on : .off
        font.selectItem(at: Settings.FontDesign.allCases.firstIndex(of: Settings.fontDesign) ?? 0)
        spacing.selectItem(at: Settings.Spacing.allCases.firstIndex(of: Settings.spacing) ?? 0)
        width.selectItem(at: Settings.Width.allCases.firstIndex(of: Settings.width) ?? 0)
        spell.state = Settings.spellCheck ? .on : .off
        smart.state = Settings.smartTypography ? .on : .off
        capture.state = QuickCapture.enabled ? .on : .off
        preview.state = UserDefaults.standard.bool(forKey: "showSyntax") ? .off : .on
        daily.stringValue = Settings.dailyFolder
        template.stringValue = Settings.dailyTemplate
        if window?.isVisible != true { window?.center() }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    @objc private func changed(_ sender: Any?) {
        switch sender as? NSObject {
        case mode: Palette.mode = Palette.Mode.allCases[mode.indexOfSelectedItem]
        case theme: Palette.theme = Palette.Theme.allCases[theme.indexOfSelectedItem]
        case translucent: Palette.translucent = translucent.state == .on
        case updates:
            Updater.shared.automatic = updates.state == .on
            if Updater.shared.automatic { Updater.shared.checkInBackgroundIfDue() }
        case font: Settings.fontDesign = Settings.FontDesign.allCases[font.indexOfSelectedItem]
        case spacing: Settings.spacing = Settings.Spacing.allCases[spacing.indexOfSelectedItem]
        case width: Settings.width = Settings.Width.allCases[width.indexOfSelectedItem]
        case spell: Settings.spellCheck = spell.state == .on
        case smart: Settings.smartTypography = smart.state == .on
        case vim: Vim.enabled = vim.state == .on
        case capture: QuickCapture.enabled = capture.state == .on
        case preview:
            UserDefaults.standard.set(preview.state == .off, forKey: "showSyntax")
            Settings.changed()
        default: break
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        let clean = { (s: String) in s.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")) }
        if (obj.object as? NSTextField) === daily { Settings.dailyFolder = clean(daily.stringValue) }
        if (obj.object as? NSTextField) === template { Settings.dailyTemplate = clean(template.stringValue) }
    }
}

/// A row of colour swatches for the accent; the first follows the system accent.
final class AccentPicker: NSView {
    var onPick: ((Palette.Accent) -> Void)?
    var selected: Palette.Accent = .system { didSet { needsDisplay = true } }
    private let size: CGFloat = 18, gap: CGFloat = 8

    override var intrinsicContentSize: NSSize {
        NSSize(width: CGFloat(Palette.Accent.allCases.count) * (size + gap) - gap + 4, height: size + 4)
    }
    override var isFlipped: Bool { true }

    private func rect(_ i: Int) -> NSRect { NSRect(x: 2 + CGFloat(i) * (size + gap), y: 2, width: size, height: size) }

    override func draw(_ dirtyRect: NSRect) {
        for (i, a) in Palette.Accent.allCases.enumerated() {
            let r = rect(i)
            let dot = NSBezierPath(ovalIn: r)
            if a == .system {
                // Half the system accent, half grey: "whatever macOS uses".
                NSColor.controlAccentColor.setFill(); dot.fill()
                NSGraphicsContext.saveGraphicsState()
                dot.addClip()
                NSColor.systemGray.setFill()
                NSRect(x: r.midX, y: r.minY, width: r.width / 2, height: r.height).fill()
                NSGraphicsContext.restoreGraphicsState()
            } else {
                a.base.setFill(); dot.fill()
            }
            NSColor.black.withAlphaComponent(0.12).setStroke()
            dot.lineWidth = 0.5
            dot.stroke()
            if a == selected {
                let inner = NSBezierPath(ovalIn: r.insetBy(dx: 6, dy: 6))
                NSColor.white.setFill(); inner.fill()
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        for (i, a) in Palette.Accent.allCases.enumerated() where rect(i).insetBy(dx: -gap / 2, dy: -4).contains(p) {
            selected = a
            onPick?(a)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        toolTip = Palette.Accent.allCases.enumerated().first { rect($0.offset).contains(p) }?.element.title
    }
}

/// File ▸ Open Recent Vault: the last few vault folders.
final class RecentVaults: NSObject, NSMenuDelegate {
    static let shared = RecentVaults()
    private let key = "recentVaults"

    var paths: [String] { UserDefaults.standard.stringArray(forKey: key) ?? [] }

    func add(_ path: String) {
        UserDefaults.standard.set(Array(([path] + paths.filter { $0 != path }).prefix(8)), forKey: key)
    }

    func remove(_ path: String) {
        UserDefaults.standard.set(paths.filter { $0 != path }, forKey: key)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let current = UserDefaults.standard.string(forKey: "vaultPath")
        for p in paths {
            let item = NSMenuItem(title: (p as NSString).lastPathComponent, action: Selector(("openRecentVault:")), keyEquivalent: "")
            item.representedObject = p
            item.toolTip = (p as NSString).abbreviatingWithTildeInPath
            item.state = p == current ? .on : .off
            menu.addItem(item)
        }
        if paths.isEmpty {
            menu.addItem(NSMenuItem(title: "No Recent Vaults", action: nil, keyEquivalent: ""))
        } else {
            menu.addItem(.separator())
            let clear = NSMenuItem(title: "Clear Menu", action: #selector(clear), keyEquivalent: "")
            clear.target = self
            menu.addItem(clear)
        }
    }

    @objc private func clear() { UserDefaults.standard.removeObject(forKey: key) }
}

/// Pinned notes, per vault, shown at the top of the sidebar.
enum Pins {
    private static func key(_ v: Vault) -> String { "pinned:" + v.root.path }

    static func list(for v: Vault) -> [URL] {
        (UserDefaults.standard.stringArray(forKey: key(v)) ?? []).map { v.fileURL($0) }
    }

    static func toggle(_ url: URL, in v: Vault) {
        var paths = UserDefaults.standard.stringArray(forKey: key(v)) ?? []
        if let i = paths.firstIndex(of: url.path) { paths.remove(at: i) } else { paths.append(url.path) }
        UserDefaults.standard.set(paths, forKey: key(v))
    }

    /// Keeps pins pointing at notes that were renamed or moved.
    static func moved(_ from: URL, to: URL, in v: Vault) {
        let paths = (UserDefaults.standard.stringArray(forKey: key(v)) ?? []).map { p -> String in
            p == from.path || p.hasPrefix(from.path + "/") ? to.path + p.dropFirst(from.path.count) : p
        }
        UserDefaults.standard.set(paths, forKey: key(v))
    }
}
