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

/// A one-point rule in the theme's border colour.
final class Hairline: NSView {
    override func draw(_ dirtyRect: NSRect) { Palette.border.setFill(); bounds.fill() }
}

/// The open notes, shown as pills in the title bar.
final class TabStrip: NSView {
    struct Tab { let title: String; let subtitle: String? }
    var onSelect: ((Int) -> Void)?
    var onClose: ((Int) -> Void)?
    var onNew: (() -> Void)?

    private(set) var tabs: [Tab] = []
    private(set) var active = 0
    private var items: [TabItem] = []
    private lazy var plus = HoverButton("plus", "New Tab (⌘T)", size: 11, target: self, action: #selector(newTab))

    static let height: CGFloat = 36

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        addSubview(plus)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    // Empty space between and after the tabs still drags the window, like the rest of the title bar.
    override var mouseDownCanMoveWindow: Bool { true }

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
        let available = bounds.width - 36 - CGFloat(max(0, items.count - 1)) * 4
        var widths = items.map(\.naturalWidth)
        let total = widths.reduce(0, +)
        if total > available, items.indices.contains(active) {
            // Too many to fit: the open note keeps its whole title (within reason), the rest share what's left.
            let own = min(widths[active], max(90, available * 0.45))
            let others = total - widths[active]
            let room = max(0, available - own)
            for i in widths.indices {
                widths[i] = i == active ? own : max(44, (others > 0 ? widths[i] * room / others : 0).rounded(.down))
            }
        } else if total > available, total > 0 {
            widths = widths.map { max(44, ($0 * available / total).rounded(.down)) }
        }
        var x: CGFloat = 0
        for (i, item) in items.enumerated() {
            item.frame = NSRect(x: x, y: 2, width: widths[i], height: bounds.height - 4)
            x += widths[i] + 4
        }
        plus.frame = NSRect(x: min(x, bounds.width - 30) + 2, y: (bounds.height - 28) / 2, width: 28, height: 28)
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
            needsLayout = true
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
    override var mouseDownCanMoveWindow: Bool { false }

    var naturalWidth: CGFloat { min(220, max(110, label.intrinsicContentSize.width + 62)) }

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
        needsLayout = true
        needsDisplay = true
    }

    private func updateClose() { close.isHidden = !(isActive || hovering) }

    override func layout() {
        super.layout()
        let h = bounds.height
        close.frame = NSRect(x: bounds.width - 26, y: (h - 18) / 2, width: 18, height: 18)
        label.sizeToFit()
        let x: CGFloat = isActive ? 24 : 12
        // The close button shows only on the open tab or under the pointer; otherwise the title gets that room.
        let tail: CGFloat = isActive || hovering ? 30 : 10
        label.frame = NSRect(x: x, y: (h - label.frame.height) / 2, width: max(0, bounds.width - x - tail), height: label.frame.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        let pill = NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8)
        if isActive {
            NSColor.labelColor.withAlphaComponent(0.09).setFill()
            pill.fill()
            Palette.accent.setFill()
            NSBezierPath(ovalIn: NSRect(x: 11, y: bounds.midY - 3, width: 6, height: 6)).fill()
        } else {
            // Every tab is a visible shape, so a row of them doesn't read as loose text.
            NSColor.labelColor.withAlphaComponent(0.035 + 0.04 * glow).setFill()
            pill.fill()
            Palette.border.setStroke()
            let edge = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
            edge.lineWidth = 1
            edge.stroke()
        }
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
