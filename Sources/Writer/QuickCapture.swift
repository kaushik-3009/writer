import AppKit
import Carbon.HIToolbox

/// ⌃⌥N from any app: a small floating field; Return appends the text to Inbox.md as a timestamped
/// bullet and hands focus back to the app you were in. Uses a Carbon hot key, so it needs no
/// accessibility permission and costs nothing while idle.
final class QuickCapture: NSObject, NSTextFieldDelegate, NSWindowDelegate {
    static let shared = QuickCapture()

    /// Where captures go; set by the app delegate when a vault opens.
    var vaultRoot: URL?
    var onCaptured: ((URL) -> Void)?

    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var panel: NSPanel?
    private let field = NSTextField()
    private var wasActive = false

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "quickCapture") }
        set { UserDefaults.standard.set(newValue, forKey: "quickCapture"); shared.update() }
    }
    static var noteName: String { UserDefaults.standard.string(forKey: "captureNote") ?? "Inbox" }

    func update() { Self.enabled ? register() : unregister() }

    private func register() {
        guard hotKey == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { QuickCapture.shared.show() }
            return noErr
        }, 1, &spec, nil, &handler)
        let id = EventHotKeyID(signature: OSType(0x5752_4954), id: 1)   // 'WRIT'
        RegisterEventHotKey(UInt32(kVK_ANSI_N), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &hotKey)
    }

    private func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
    }

    // MARK: Panel

    private func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 64),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.isFloatingPanel = true
        p.level = .floating
        p.hidesOnDeactivate = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.delegate = self
        let fx = NSVisualEffectView()
        fx.material = .popover
        fx.state = .active
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 14
        fx.layer?.masksToBounds = true
        p.contentView = fx
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 20)
        field.delegate = self
        field.cell?.isScrollable = true
        field.cell?.usesSingleLineMode = true
        field.translatesAutoresizingMaskIntoConstraints = false
        fx.addSubview(field)
        NSLayoutConstraint.activate([
            field.centerYAnchor.constraint(equalTo: fx.centerYAnchor),
            field.leadingAnchor.constraint(equalTo: fx.leadingAnchor, constant: 20),
            field.trailingAnchor.constraint(equalTo: fx.trailingAnchor, constant: -20),
        ])
        return p
    }

    func show() {
        guard vaultRoot != nil else { NSSound.beep(); return }
        let p = panel ?? makePanel()
        panel = p
        field.placeholderString = "Capture to \(Self.noteName)…"
        field.stringValue = ""
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let f = screen?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: f.midX - p.frame.width / 2, y: f.minY + f.height * 0.68))
        }
        wasActive = NSApp.isActive
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        p.makeFirstResponder(field)
    }

    private func dismiss() {
        panel?.orderOut(nil)
        if !wasActive { NSApp.hide(nil) }   // back to whatever you were doing
    }

    func windowDidResignKey(_ notification: Notification) { panel?.orderOut(nil) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        switch sel {
        case #selector(NSResponder.insertNewline(_:)):
            let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty, let u = append(text) { onCaptured?(u) }
            dismiss()
        case #selector(NSResponder.cancelOperation(_:)):
            dismiss()
        default:
            return false
        }
        return true
    }

    /// Appends "- HH:mm text" to the capture note, creating it if needed.
    @discardableResult
    func append(_ text: String, now: Date = Date()) -> URL? {
        guard let root = vaultRoot else { return nil }
        let url = root.appendingPathComponent(Self.noteName + ".md")
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        var existing = (try? String(contentsOf: url, encoding: .utf8)) ?? "# \(Self.noteName)\n"
        if !existing.hasSuffix("\n") { existing += "\n" }
        let line = "- \(f.string(from: now)) \(text)\n"
        do { try (existing + line).write(to: url, atomically: true, encoding: .utf8) } catch { return nil }
        return url
    }
}
