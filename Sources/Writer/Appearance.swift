import AppKit

/// Writer's own surface colours, so the window reads as one tool rather than stock panels.
/// Every colour is dynamic: it follows light and dark mode and the theme, accent and
/// translucency chosen in Settings, so changing them only needs a redraw.
enum Palette {
    enum Theme: String, CaseIterable {
        case graphite, midnight, paper, ink
        var title: String { rawValue.capitalized }
        /// (light, dark) pairs for the editor, the chrome around it, and hairlines.
        fileprivate var hex: (editor: (UInt32, UInt32), chrome: (UInt32, UInt32), border: (UInt32, UInt32)) {
            switch self {
            case .graphite: return ((0xFFFFFF, 0x18191D), (0xF5F5F7, 0x1F2025), (0xE3E3E8, 0x2C2D33))
            case .midnight: return ((0xFBFCFF, 0x141821), (0xEEF1F7, 0x1A1F2B), (0xDDE2EC, 0x283042))
            case .paper:    return ((0xFFFDF8, 0x1E1C19), (0xF4F0E8, 0x26231F), (0xE5DFD3, 0x37332D))
            case .ink:      return ((0xFFFFFF, 0x000000), (0xF2F2F2, 0x0B0B0C), (0xE0E0E0, 0x1F1F22))
            }
        }
    }

    enum Accent: String, CaseIterable {
        case system, blue, purple, pink, red, orange, yellow, green, teal, graphite
        var title: String { self == .system ? "System" : rawValue.capitalized }
        var base: NSColor {
            switch self {
            case .system: return .controlAccentColor
            case .blue: return .systemBlue
            case .purple: return .systemPurple
            case .pink: return .systemPink
            case .red: return .systemRed
            case .orange: return .systemOrange
            case .yellow: return .systemYellow
            case .green: return .systemGreen
            case .teal: return .systemTeal
            case .graphite: return .systemGray
            }
        }
    }

    enum Mode: String, CaseIterable {
        case system, light, dark
        var title: String { rawValue.capitalized }
        var appearance: NSAppearance? {
            switch self {
            case .system: return nil
            case .light: return NSAppearance(named: .aqua)
            case .dark: return NSAppearance(named: .darkAqua)
            }
        }
    }

    private static let d = UserDefaults.standard
    static var theme = Theme(rawValue: d.string(forKey: "theme") ?? "") ?? .graphite {
        didSet { d.set(theme.rawValue, forKey: "theme"); refresh() }
    }
    static var accentChoice = Accent(rawValue: d.string(forKey: "accent") ?? "") ?? .system {
        didSet { d.set(accentChoice.rawValue, forKey: "accent"); refresh() }
    }
    static var mode = Mode(rawValue: d.string(forKey: "appearanceMode") ?? "") ?? .system {
        didSet { d.set(mode.rawValue, forKey: "appearanceMode"); refresh() }
    }
    /// Let the desktop show through the sidebar, tab strip, status bar and side panel.
    static var translucent = d.bool(forKey: "translucent") {
        didSet { d.set(translucent, forKey: "translucent"); refresh() }
    }

    private static func isDark(_ app: NSAppearance) -> Bool { app.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
    private static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
    static func dyn(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { rgb(isDark($0) ? dark : light) }
    }
    private static func themed(_ pick: @escaping (Theme) -> (UInt32, UInt32), alpha: @escaping (Bool) -> CGFloat = { _ in 1 }) -> NSColor {
        NSColor(name: nil) { app in
            let pair = pick(theme)
            let dark = isDark(app)
            return rgb(dark ? pair.1 : pair.0, alpha(dark))
        }
    }

    /// A theme's own colours (for the previews in Settings), following light and dark mode.
    static func preview(_ t: Theme) -> (editor: NSColor, chrome: NSColor, border: NSColor) {
        (NSColor(name: nil) { rgb(isDark($0) ? t.hex.editor.1 : t.hex.editor.0) },
         NSColor(name: nil) { rgb(isDark($0) ? t.hex.chrome.1 : t.hex.chrome.0) },
         NSColor(name: nil) { rgb(isDark($0) ? t.hex.border.1 : t.hex.border.0) })
    }

    /// The writing surface.
    static let editor = themed { $0.hex.editor }
    /// Sidebar, tab strip, status bar and side panel. Partly see-through when translucent.
    static let chrome = themed({ $0.hex.chrome }, alpha: { dark in translucent ? (dark ? 0.62 : 0.55) : 1 })
    static let panel = chrome
    /// Hairlines between areas.
    static let border = themed { $0.hex.border }
    /// Selected rows and hovered controls.
    static let selection = NSColor(name: nil) { app in
        isDark(app) ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.06)
    }
    /// The chosen accent: caret, active tab, tags, checkboxes, the graph.
    static let accent = NSColor(name: nil) { app in resolve(accentChoice.base, in: app) }
    /// Links: the accent when one is chosen, the system link blue otherwise.
    static let link = NSColor(name: nil) { app in
        resolve(accentChoice == .system ? .linkColor : accentChoice.base, in: app)
    }

    private static func resolve(_ c: NSColor, in app: NSAppearance) -> NSColor {
        var out = c
        app.performAsCurrentDrawingAppearance { out = c.usingColorSpace(.sRGB) ?? c }
        return out
    }

    static func applyMode() { NSApp.appearance = mode.appearance }

    /// Redraw every window and restyle the notes after an appearance change.
    static func refresh() {
        applyMode()
        for w in NSApp.windows {
            guard let root = w.contentView?.superview ?? w.contentView else { continue }
            redraw(root)
        }
        NotificationCenter.default.post(name: .writerSettingsChanged, object: nil)
    }
    private static func redraw(_ v: NSView) {
        v.needsDisplay = true
        v.needsLayout = true
        (v as? SurfaceView)?.syncBlur()
        v.subviews.forEach(redraw)
    }
}

/// A plain view filled with a (dynamic) colour that follows light and dark mode.
/// With `blurs` set it puts a window-material blur behind itself whenever Writer is translucent.
final class SurfaceView: NSView {
    var color: NSColor { didSet { needsDisplay = true } }
    var onAppearance: (() -> Void)?
    var blurs = false { didSet { syncBlur() } }
    private var effect: NSVisualEffectView?
    private var tint: NSView?

    init(_ color: NSColor, blurs: Bool = false) {
        self.color = color
        super.init(frame: .zero)
        wantsLayer = true
        self.blurs = blurs
        syncBlur()
    }
    required init?(coder: NSCoder) { fatalError() }

    func syncBlur() {
        let want = blurs && Palette.translucent
        if want, effect == nil {
            let e = NSVisualEffectView(frame: bounds)
            e.material = .underWindowBackground
            e.blendingMode = .behindWindow
            e.state = .followsWindowActiveState
            e.autoresizingMask = [.width, .height]
            let t = NSView(frame: e.bounds)
            t.wantsLayer = true
            t.autoresizingMask = [.width, .height]
            e.addSubview(t)
            tint = t
            addSubview(e, positioned: .below, relativeTo: subviews.first)
            effect = e
        } else if !want, let e = effect {
            e.removeFromSuperview()
            effect = nil
            tint = nil
        }
        needsDisplay = true
    }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            // Blurred: the tint sits on the material inside the effect view; the view itself stays clear.
            layer?.backgroundColor = tint == nil ? color.cgColor : NSColor.clear.cgColor
            tint?.layer?.backgroundColor = color.cgColor
        }
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        onAppearance?()
    }
}
