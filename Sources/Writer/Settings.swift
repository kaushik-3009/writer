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

/// Writer ▸ Settings… (⌘,): sections down the side, grouped rows on the right; every change applies at once.
final class SettingsWindowController: NSWindowController, NSTextFieldDelegate {
    static let shared = SettingsWindowController()

    enum Section: Int, CaseIterable {
        case general, appearance, editor, keys, updates
        var title: String { ["General", "Appearance", "Editor", "Keys", "Updates"][rawValue] }
        var symbol: String { ["gearshape", "circle.lefthalf.filled", "textformat", "keyboard", "arrow.down.circle"][rawValue] }
    }

    private let font = NSPopUpButton()
    private let spacing = NSSegmentedControl(labels: Settings.Spacing.allCases.map(\.title), trackingMode: .selectOne, target: nil, action: nil)
    private let width = NSSegmentedControl(labels: Settings.Width.allCases.map(\.title), trackingMode: .selectOne, target: nil, action: nil)
    private let mode = NSSegmentedControl(labels: Palette.Mode.allCases.map { $0 == .system ? "Auto" : $0.title },
                                          trackingMode: .selectOne, target: nil, action: nil)
    private let spell = NSSwitch()
    private let smart = NSSwitch()
    private let capture = NSSwitch()
    private let preview = NSSwitch()
    private let translucent = NSSwitch()
    private let updates = NSSwitch()
    private let vim = NSSwitch()
    private let daily = NSTextField()
    private let template = NSTextField()
    private let accent = AccentPicker()
    private var themeCards: [ThemeCard] = []
    private var sectionButtons: [SectionButton] = []
    private let heading = NSTextField(labelWithString: "")
    private let page = NSView()
    private(set) var section: Section = Section(rawValue: UserDefaults.standard.integer(forKey: "settingsSection")) ?? .general

    private init() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 500),
                         styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: true)
        w.title = "Settings"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        super.init(window: w)

        font.addItems(withTitles: Settings.FontDesign.allCases.map(\.title))
        for c in [font, spacing, width, mode, spell, smart, capture, preview, translucent, updates, vim] as [NSControl] {
            c.target = self
            c.action = #selector(changed(_:))
        }
        for f in [daily, template] {
            f.delegate = self
            f.bezelStyle = .roundedBezel
            f.controlSize = .large
            f.font = .systemFont(ofSize: 13)
            f.widthAnchor.constraint(equalToConstant: 220).isActive = true
        }
        daily.placeholderString = "Journal"
        template.placeholderString = "Templates/Daily.md"
        accent.onPick = { Palette.accentChoice = $0 }

        // Sidebar
        let side = SurfaceView(Palette.chrome, blurs: true)
        let list = NSStackView()
        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 2
        for s in Section.allCases {
            let b = SectionButton(s.title, s.symbol, target: self, action: #selector(pick(_:)))
            b.tag = s.rawValue
            b.widthAnchor.constraint(equalToConstant: 168).isActive = true
            b.heightAnchor.constraint(equalToConstant: 30).isActive = true
            sectionButtons.append(b)
            list.addArrangedSubview(b)
        }
        let line = Hairline()

        // Content
        let main = SurfaceView(Palette.editor)
        heading.font = .systemFont(ofSize: 20, weight: .bold)
        for v in [side, line, main, list, heading, page] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false }
        let root = NSView()
        for v in [side, line, main] { root.addSubview(v) }
        side.addSubview(list)
        main.addSubview(heading)
        main.addSubview(page)
        NSLayoutConstraint.activate([
            side.topAnchor.constraint(equalTo: root.topAnchor),
            side.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            side.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            side.widthAnchor.constraint(equalToConstant: 190),
            line.topAnchor.constraint(equalTo: root.topAnchor),
            line.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            line.leadingAnchor.constraint(equalTo: side.trailingAnchor),
            line.widthAnchor.constraint(equalToConstant: 1),
            main.topAnchor.constraint(equalTo: root.topAnchor),
            main.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            main.leadingAnchor.constraint(equalTo: line.trailingAnchor),
            main.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            list.topAnchor.constraint(equalTo: side.topAnchor, constant: 52),
            list.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 11),
            heading.topAnchor.constraint(equalTo: main.topAnchor, constant: 22),
            heading.leadingAnchor.constraint(equalTo: main.leadingAnchor, constant: 32),
            page.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 18),
            page.leadingAnchor.constraint(equalTo: main.leadingAnchor, constant: 32),
            page.trailingAnchor.constraint(equalTo: main.trailingAnchor, constant: -32),
            page.bottomAnchor.constraint(lessThanOrEqualTo: main.bottomAnchor, constant: -24),
        ])
        w.contentView = root
        w.setContentSize(NSSize(width: 720, height: 520))
        show(section, animated: false)
    }
    required init?(coder: NSCoder) { fatalError() }

    func present() {
        sync()
        if window?.isVisible != true { window?.center() }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Puts every control in step with the stored settings.
    private func sync() {
        mode.selectedSegment = Palette.Mode.allCases.firstIndex(of: Palette.mode) ?? 0
        accent.selected = Palette.accentChoice
        translucent.state = Palette.translucent ? .on : .off
        updates.state = Updater.shared.automatic ? .on : .off
        vim.state = Vim.enabled ? .on : .off
        font.selectItem(at: Settings.FontDesign.allCases.firstIndex(of: Settings.fontDesign) ?? 0)
        spacing.selectedSegment = Settings.Spacing.allCases.firstIndex(of: Settings.spacing) ?? 0
        width.selectedSegment = Settings.Width.allCases.firstIndex(of: Settings.width) ?? 0
        spell.state = Settings.spellCheck ? .on : .off
        smart.state = Settings.smartTypography ? .on : .off
        capture.state = QuickCapture.enabled ? .on : .off
        preview.state = UserDefaults.standard.bool(forKey: "showSyntax") ? .off : .on
        daily.stringValue = Settings.dailyFolder
        template.stringValue = Settings.dailyTemplate
        themeCards.forEach { $0.needsDisplay = true }
    }

    @objc private func pick(_ sender: NSButton) {
        guard let s = Section(rawValue: sender.tag), s != section else { return }
        show(s, animated: true)
    }

    /// Shows one section (for the menu, tests and the sidebar).
    func show(_ s: Section, animated: Bool) {
        section = s
        UserDefaults.standard.set(s.rawValue, forKey: "settingsSection")
        for b in sectionButtons { b.isSelected = b.tag == s.rawValue }
        heading.stringValue = s.title
        page.subviews.forEach { $0.removeFromSuperview() }
        let v = build(s)
        v.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(v)
        NSLayoutConstraint.activate([
            v.topAnchor.constraint(equalTo: page.topAnchor),
            v.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            v.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            v.bottomAnchor.constraint(equalTo: page.bottomAnchor),
        ])
        if animated {
            v.alphaValue = 0
            Motion.animate(Motion.normal) { v.animator().alphaValue = 1 }
        }
    }

    private func build(_ s: Section) -> NSView {
        switch s {
        case .general:
            return Self.stack([
                Self.group([
                    Self.row("Daily notes folder", "A folder inside your vault.", daily),
                    Self.row("Daily note template", "Its text starts each new day.", template),
                ]),
                Self.group([
                    Self.row("Quick capture", "Press ⌃⌥N in any app to jot into Inbox.", capture),
                ]),
            ])
        case .appearance:
            let cards = NSStackView()
            cards.distribution = .fillEqually
            cards.spacing = 12
            themeCards = Palette.Theme.allCases.map { t in
                let c = ThemeCard(t)
                c.onPick = { [weak self] in Palette.theme = t; self?.themeCards.forEach { $0.needsDisplay = true } }
                cards.addArrangedSubview(c)
                c.heightAnchor.constraint(equalToConstant: 92).isActive = true
                return c
            }
            return Self.stack([
                Self.caption("Theme"),
                cards,
                Self.group([
                    Self.row("Appearance", nil, mode),
                    Self.row("Accent colour", nil, accent),
                    Self.row("Translucent sidebar and panels", "Lets the desktop show through softly.", translucent),
                ]),
            ])
        case .editor:
            return Self.stack([
                Self.group([
                    Self.row("Font", nil, font),
                    Self.row("Line spacing", nil, spacing),
                    Self.row("Text width", nil, width),
                ]),
                Self.group([
                    Self.row("Hide Markdown syntax", "Shows **marks** only on the line you’re editing.", preview),
                    Self.row("Check spelling while typing", nil, spell),
                    Self.row("Smart quotes and dashes", "Curly quotes and em dashes as you type.", smart),
                ]),
            ])
        case .keys:
            return Self.stack([
                Self.group([
                    Self.row("Vim keys", "Esc for normal mode, i to type. ⌘ shortcuts work in every mode.", vim),
                ]),
                Self.note("Every command, with its shortcut, is in the command palette: ⇧⌘P."),
            ])
        case .updates:
            let now = NSButton(title: "Check Now", target: Updater.shared, action: #selector(Updater.checkNow(_:)))
            now.bezelStyle = .push
            return Self.stack([
                Self.group([
                    Self.row("Check for updates once a day", "Writer goes online only for this, and only if it’s on.", updates),
                    Self.row("Writer \(Updater.currentVersion)", nil, now),
                ]),
            ])
        }
    }

    // MARK: Building blocks

    private static func stack(_ views: [NSView]) -> NSView {
        let s = NSStackView(views: views)
        s.orientation = .vertical
        s.alignment = .leading
        s.spacing = 14
        for v in views where !(v is NSTextField) {
            v.translatesAutoresizingMaskIntoConstraints = false
            v.widthAnchor.constraint(equalTo: s.widthAnchor).isActive = true
        }
        return s
    }

    private static func caption(_ s: String) -> NSTextField {
        let l = NSTextField(labelWithString: s)
        l.font = .systemFont(ofSize: 12, weight: .semibold)
        l.textColor = .secondaryLabelColor
        return l
    }

    private static func note(_ s: String) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: s)
        l.font = .systemFont(ofSize: 12)
        l.textColor = .secondaryLabelColor
        return l
    }

    /// Rows in a rounded box, divided by hairlines.
    private static func group(_ rows: [NSView]) -> NSView {
        let box = GroupBox()
        let s = NSStackView()
        s.orientation = .vertical
        s.spacing = 0
        s.translatesAutoresizingMaskIntoConstraints = false
        for (i, r) in rows.enumerated() {
            if i > 0 {
                let h = Hairline()
                h.translatesAutoresizingMaskIntoConstraints = false
                h.heightAnchor.constraint(equalToConstant: 1).isActive = true
                s.addArrangedSubview(h)
                h.leadingAnchor.constraint(equalTo: s.leadingAnchor, constant: 14).isActive = true
                h.trailingAnchor.constraint(equalTo: s.trailingAnchor).isActive = true
            }
            s.addArrangedSubview(r)
            r.translatesAutoresizingMaskIntoConstraints = false
            r.widthAnchor.constraint(equalTo: s.widthAnchor).isActive = true
        }
        box.addSubview(s)
        NSLayoutConstraint.activate([
            s.topAnchor.constraint(equalTo: box.topAnchor),
            s.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            s.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            s.trailingAnchor.constraint(equalTo: box.trailingAnchor),
        ])
        return box
    }

    /// A setting: its name (and a line of explanation) on the left, the control on the right.
    private static func row(_ title: String, _ detail: String?, _ control: NSView) -> NSView {
        let t = NSTextField(labelWithString: title)
        t.font = .systemFont(ofSize: 13)
        let text = NSStackView(views: [t])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        if let detail {
            let d = NSTextField(wrappingLabelWithString: detail)
            d.font = .systemFont(ofSize: 11.5)
            d.textColor = .secondaryLabelColor
            d.preferredMaxLayoutWidth = 300
            text.addArrangedSubview(d)
        }
        let r = NSView()
        for v in [text, control] {
            v.translatesAutoresizingMaskIntoConstraints = false
            r.addSubview(v)
        }
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        control.setContentCompressionResistancePriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            r.heightAnchor.constraint(greaterThanOrEqualToConstant: 46),
            // Hug the content: without this the row's height is free and can balloon after a relayout.
            { let h = r.heightAnchor.constraint(equalToConstant: 46); h.priority = .defaultLow; return h }(),
            text.leadingAnchor.constraint(equalTo: r.leadingAnchor, constant: 14),
            text.topAnchor.constraint(greaterThanOrEqualTo: r.topAnchor, constant: 9),
            text.bottomAnchor.constraint(lessThanOrEqualTo: r.bottomAnchor, constant: -9),
            text.centerYAnchor.constraint(equalTo: r.centerYAnchor),
            text.trailingAnchor.constraint(lessThanOrEqualTo: control.leadingAnchor, constant: -16),
            control.trailingAnchor.constraint(equalTo: r.trailingAnchor, constant: -14),
            control.centerYAnchor.constraint(equalTo: r.centerYAnchor),
        ])
        return r
    }

    @objc private func changed(_ sender: Any?) {
        switch sender as? NSObject {
        case mode: Palette.mode = Palette.Mode.allCases[mode.selectedSegment]
        case translucent: Palette.translucent = translucent.state == .on
        case updates:
            Updater.shared.automatic = updates.state == .on
            if Updater.shared.automatic { Updater.shared.checkInBackgroundIfDue() }
        case font: Settings.fontDesign = Settings.FontDesign.allCases[font.indexOfSelectedItem]
        case spacing: Settings.spacing = Settings.Spacing.allCases[spacing.selectedSegment]
        case width: Settings.width = Settings.Width.allCases[width.selectedSegment]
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

/// A rounded box behind a group of settings rows.
private final class GroupBox: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
        NSColor.labelColor.withAlphaComponent(0.035).setFill()
        p.fill()
        Palette.border.setStroke()
        p.stroke()
    }
}

/// A section in the Settings sidebar: icon and name, a soft accent pill when chosen, a fade on hover.
private final class SectionButton: NSButton {
    var isSelected = false { didSet { needsDisplay = true; contentTintColor = isSelected ? .labelColor : .secondaryLabelColor } }
    private var hovering = false {
        didSet { guard hovering != oldValue else { return }; Motion.animate { animator().glow = hovering ? 1 : 0 } }
    }
    @objc dynamic var glow: CGFloat = 0 { didSet { needsDisplay = true } }
    override class func defaultAnimation(forKey key: NSAnimatablePropertyKey) -> Any? {
        key == "glow" ? CABasicAnimation() : super.defaultAnimation(forKey: key)
    }

    convenience init(_ title: String, _ symbol: String, target: AnyObject, action: Selector) {
        self.init(frame: .zero)
        self.title = "  " + title
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .regular))
        imagePosition = .imageLeading
        alignment = .left
        isBordered = false
        font = .systemFont(ofSize: 13)
        contentTintColor = .secondaryLabelColor
        self.target = target
        self.action = action
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        let p = NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7)
        if isSelected {
            Palette.accent.withAlphaComponent(0.22).setFill(); p.fill()
        } else if glow > 0.001 {
            NSColor.labelColor.withAlphaComponent(0.06 * glow).setFill(); p.fill()
        }
        // Inset the icon and title from the pill's edge.
        NSGraphicsContext.saveGraphicsState()
        let t = NSAffineTransform()
        t.translateX(by: 8, yBy: 0)
        t.concat()
        super.draw(dirtyRect)
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// A small picture of a theme: sidebar, a heading and two lines of text, in the theme's own colours.
private final class ThemeCard: NSView {
    let theme: Palette.Theme
    var onPick: (() -> Void)?
    init(_ t: Palette.Theme) {
        theme = t
        super.init(frame: .zero)
        setAccessibilityRole(.button)
        setAccessibilityLabel(t.title)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let c = Palette.preview(theme)
        let on = Palette.theme == theme
        let card = NSRect(x: 1, y: 1, width: bounds.width - 2, height: bounds.height - 24)
        let path = NSBezierPath(roundedRect: card, xRadius: 9, yRadius: 9)
        c.editor.setFill(); path.fill()
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        c.chrome.setFill()
        NSRect(x: card.minX, y: card.minY, width: card.width * 0.28, height: card.height).fill()
        NSGraphicsContext.restoreGraphicsState()
        let x = card.minX + card.width * 0.36
        NSColor.labelColor.withAlphaComponent(0.85).setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: card.minY + 14, width: card.width * 0.4, height: 6), xRadius: 3, yRadius: 3).fill()
        NSColor.secondaryLabelColor.withAlphaComponent(0.5).setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: card.minY + 28, width: card.width * 0.52, height: 4), xRadius: 2, yRadius: 2).fill()
        NSBezierPath(roundedRect: NSRect(x: x, y: card.minY + 38, width: card.width * 0.38, height: 4), xRadius: 2, yRadius: 2).fill()
        (on ? Palette.accent : c.border).setStroke()
        path.lineWidth = on ? 2 : 1
        path.stroke()
        let title = NSAttributedString(string: theme.title, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: on ? .medium : .regular),
            .foregroundColor: on ? NSColor.labelColor : NSColor.secondaryLabelColor])
        let size = title.size()
        title.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: card.maxY + 5))
    }

    override func mouseDown(with event: NSEvent) { onPick?() }
    override func accessibilityPerformPress() -> Bool { onPick?(); return true }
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
