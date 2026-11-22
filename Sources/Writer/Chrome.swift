import AppKit

/// Shared timing for the small bits of motion in the window. Honours Reduce Motion.
enum Motion {
    static let quick = 0.14
    static let normal = 0.22
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static func animate(_ duration: Double = quick, _ changes: () -> Void, done: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = reduced ? 0 : duration
            c.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
            c.allowsImplicitAnimation = true
            changes()
        }, completionHandler: done)
    }
}

/// A quiet icon button: secondary tint, and a soft rounded highlight that fades in under the pointer.
/// Used in the toolbar, the sidebar header, the inspector and the tab strip so they all look alike.
final class HoverButton: NSButton {
    private var hovering = false {
        didSet {
            guard hovering != oldValue else { return }
            tint()
            Motion.animate(hovering ? Motion.quick : Motion.normal) { animator().glow = hovering ? 1 : 0 }
        }
    }
    /// The highlight's strength, 0…1; animated.
    @objc dynamic var glow: CGFloat = 0 { didSet { needsDisplay = true } }
    /// A selected button: accent tint and no hover highlight (its container draws the selection).
    var isOn = false { didSet { tint(); needsDisplay = true } }
    var radius: CGFloat = 7

    override class func defaultAnimation(forKey key: NSAnimatablePropertyKey) -> Any? {
        key == "glow" ? CABasicAnimation() : super.defaultAnimation(forKey: key)
    }

    convenience init(_ symbol: String, _ tip: String, size: CGFloat = 13, target: AnyObject?, action: Selector?) {
        self.init(frame: .zero)
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .regular))
        imagePosition = .imageOnly
        imageScaling = .scaleNone
        isBordered = false
        toolTip = tip
        setAccessibilityLabel(tip)
        self.target = target
        self.action = action
        tint()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); hovering = false; glow = 0 }

    override func draw(_ dirtyRect: NSRect) {
        let a = isOn ? 0 : 0.08 * glow + (isHighlighted ? 0.07 : 0)
        if a > 0.001 {
            NSColor.labelColor.withAlphaComponent(a).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: radius, yRadius: radius).fill()
        }
        super.draw(dirtyRect)
    }

    private func tint() { contentTintColor = isOn ? Palette.accent : hovering ? .labelColor : .secondaryLabelColor }
}

/// The row of open notes above the editor.
final class TabStrip: NSView {
    struct Tab { let title: String; let subtitle: String? }
    var onSelect: ((Int) -> Void)?
    var onClose: ((Int) -> Void)?
    var onNew: (() -> Void)?

    private(set) var tabs: [Tab] = []
    private(set) var active = 0
    private var items: [TabItem] = []
    private lazy var plus = HoverButton("plus", "New Tab (⌘T)", size: 11, target: self, action: #selector(newTab))

    static let height: CGFloat = 34

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        addSubview(plus)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func set(_ tabs: [Tab], active: Int) {
        self.tabs = tabs
        self.active = active
        while items.count < tabs.count {
            let item = TabItem()
            item.strip = self
            addSubview(item, positioned: .below, relativeTo: plus)
            items.append(item)
        }
        while items.count > tabs.count { items.removeLast().removeFromSuperview() }
        for (i, t) in tabs.enumerated() {
            items[i].index = i
            items[i].configure(t, active: i == active)
        }
        needsLayout = true
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        let available = bounds.width - 36
        let natural = items.map(\.naturalWidth)
        let total = natural.reduce(0, +)
        let scale = total > available && total > 0 ? available / total : 1
        var x: CGFloat = 0
        for (i, item) in items.enumerated() {
            let w = max(64, (natural[i] * scale).rounded(.down))
            item.frame = NSRect(x: x, y: 0, width: w, height: bounds.height)
            x += w
        }
        plus.frame = NSRect(x: min(x, bounds.width - 34) + 6, y: (bounds.height - 24) / 2, width: 24, height: 24)
    }

    override func draw(_ dirtyRect: NSRect) {
        if !Palette.translucent { Palette.chrome.setFill(); bounds.fill() }
        Palette.border.setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
    }

    @objc private func newTab() { onNew?() }

    fileprivate func clicked(_ i: Int) { onSelect?(i) }
    fileprivate func closed(_ i: Int) { onClose?(i) }
}

private final class TabItem: NSView {
    weak var strip: TabStrip?
    var index = 0
    private let label = NSTextField(labelWithString: "")
    private let close = NSButton()
    private var isActive = false
    private var hovering = false {
        didSet {
            guard hovering != oldValue else { return }
            updateClose()
            Motion.animate(hovering ? Motion.quick : Motion.normal) { animator().glow = hovering ? 1 : 0 }
        }
    }
    @objc dynamic var glow: CGFloat = 0 { didSet { needsDisplay = true } }
    override class func defaultAnimation(forKey key: NSAnimatablePropertyKey) -> Any? {
        key == "glow" ? CABasicAnimation() : super.defaultAnimation(forKey: key)
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        label.lineBreakMode = .byTruncatingTail
        label.font = .systemFont(ofSize: 12)
        addSubview(label)
        close.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close Tab")?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        close.isBordered = false
        close.contentTintColor = .secondaryLabelColor
        close.target = self
        close.action = #selector(closeTab)
        close.toolTip = "Close Tab (⌘W)"
        addSubview(close)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    var naturalWidth: CGFloat { min(220, max(110, label.intrinsicContentSize.width + 52)) }

    func configure(_ t: TabStrip.Tab, active: Bool) {
        isActive = active
        label.stringValue = t.title
        label.textColor = active ? .labelColor : .secondaryLabelColor
        label.font = .systemFont(ofSize: 12, weight: active ? .medium : .regular)
        toolTip = t.subtitle
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(t.title)
        setAccessibilityValue(active)
        updateClose()
        needsDisplay = true
    }

    private func updateClose() { close.isHidden = !(isActive || hovering) }

    override func layout() {
        super.layout()
        let h = bounds.height
        close.frame = NSRect(x: bounds.width - 26, y: (h - 18) / 2, width: 18, height: 18)
        label.sizeToFit()
        label.frame = NSRect(x: 14, y: (h - label.frame.height) / 2, width: bounds.width - 44, height: label.frame.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        if isActive {
            Palette.editor.setFill()
            bounds.fill()   // also covers the strip's bottom hairline, so the tab joins the editor
            Palette.accent.setFill()
            NSRect(x: 0, y: 0, width: bounds.width, height: 2).fill()
        } else if glow > 0.001 {
            NSColor.labelColor.withAlphaComponent(0.07 * glow).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 3, dy: 4), xRadius: 6, yRadius: 6).fill()
        }
        Palette.border.setFill()
        NSRect(x: bounds.width - 1, y: 6, width: 1, height: bounds.height - 12).fill()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func mouseDown(with event: NSEvent) { strip?.clicked(index) }
    override func otherMouseUp(with event: NSEvent) { if event.buttonNumber == 2 { strip?.closed(index) } }
    override func accessibilityPerformPress() -> Bool { strip?.clicked(index); return true }
    @objc private func closeTab() { strip?.closed(index) }
}

/// The slim bar under the editor: where you are on the left, counts and the vault on the right.
final class StatusBar: NSView {
    let left = NSTextField(labelWithString: "")
    let right = NSTextField(labelWithString: "")
    static let height: CGFloat = 24

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for l in [left, right] {
            l.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            l.textColor = .secondaryLabelColor
            l.lineBreakMode = .byTruncatingMiddle
            l.translatesAutoresizingMaskIntoConstraints = false
            addSubview(l)
        }
        left.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        right.setContentCompressionResistancePriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            left.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            left.centerYAnchor.constraint(equalTo: centerYAnchor),
            right.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            right.centerYAnchor.constraint(equalTo: centerYAnchor),
            left.trailingAnchor.constraint(lessThanOrEqualTo: right.leadingAnchor, constant: -16),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        if !Palette.translucent { Palette.chrome.setFill(); bounds.fill() }
        Palette.border.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }
}
