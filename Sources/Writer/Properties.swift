import AppKit

/// The simple YAML that notes keep between `---` lines at the top: `key: value`,
/// `key: [a, b]`, and `key:` followed by `- item` lines. Anything richer (nested maps,
/// multi-line strings, comments) is left alone and shown read-only.
struct FrontMatter: Equatable {
    enum Value: Equatable {
        case text(String)
        case list([String])
    }
    struct Field: Equatable { var key: String; var value: Value }
    var fields: [Field] = []

    /// Keys Obsidian always treats as lists.
    static let listKeys: Set<String> = ["tags", "aliases", "cssclasses"]

    /// Parses the lines between the `---` delimiters. Nil when it isn't the simple kind.
    static func parse(_ body: String) -> FrontMatter? {
        var fm = FrontMatter()
        var openList: Int?   // index of a `key:` waiting for `- item` lines
        for raw in body.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("- ") || line == "-" {
                guard let i = openList else { return nil }
                let item = unquote(String(line.dropFirst(1)).trimmingCharacters(in: .whitespaces))
                if case .list(var items) = fm.fields[i].value { items.append(item); fm.fields[i].value = .list(items) }
                continue
            }
            // Indented non-list lines mean nesting.
            if raw.first == " " || raw.first == "\t" { return nil }
            guard let colon = line.firstIndex(of: ":") else { return nil }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty, !key.hasPrefix("#"), key.range(of: #"^[^\[\]{}"'|>&*!%@`]+$"#, options: .regularExpression) != nil
            else { return nil }
            let rest = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if rest.isEmpty {
                fm.fields.append(Field(key: key, value: .list([])))
                openList = fm.fields.count - 1
            } else if rest.hasPrefix("["), rest.hasSuffix("]") {
                let inner = rest.dropFirst().dropLast()
                let items = inner.split(separator: ",").map { unquote($0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty }
                fm.fields.append(Field(key: key, value: .list(items)))
                openList = nil
            } else if rest.hasPrefix("|") || rest.hasPrefix(">") || (rest.hasPrefix("{") && !rest.hasPrefix("{{")) {
                return nil
            } else {
                let v = unquote(rest)
                fm.fields.append(Field(key: key, value: listKeys.contains(key.lowercased())
                    ? .list(v.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
                    : .text(v)))
                openList = nil
            }
        }
        // A bare `key:` with no items is an empty value, not a list (unless it's a list key).
        for i in fm.fields.indices {
            if case .list(let items) = fm.fields[i].value, items.isEmpty, !listKeys.contains(fm.fields[i].key.lowercased()) {
                fm.fields[i].value = .text("")
            }
        }
        return fm
    }

    /// The YAML body, without the `---` lines.
    func serialize() -> String {
        fields.map { f in
            switch f.value {
            case .text(let s): return s.isEmpty ? "\(f.key):" : "\(f.key): \(Self.quote(s))"
            case .list(let items):
                if items.isEmpty { return "\(f.key): []" }
                return "\(f.key):\n" + items.map { "  - \(Self.quote($0))" }.joined(separator: "\n")
            }
        }.joined(separator: "\n")
    }

    private static func unquote(_ s: String) -> String {
        if s.count >= 2, let f = s.first, f == s.last, f == "\"" || f == "'" { return String(s.dropFirst().dropLast()) }
        return s
    }
    private static func quote(_ s: String) -> String {
        let special = s.contains(": ") || s.contains(" #") || s.hasSuffix(":")
            || s.first.map { "[]{}#&*!|>'\"%@`,-?".contains($0) } == true
        return special ? "\"" + s.replacingOccurrences(of: "\"", with: "\\\"") + "\"" : s
    }

    /// Splits a note into its front matter body and the range of the whole `---` block.
    static func split(_ ns: NSString) -> (body: String, range: NSRange)? {
        guard let r = MarkdownHighlighter.frontMatter(ns) else { return nil }
        let block = ns.substring(with: r)
        var lines = block.components(separatedBy: "\n")
        if lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
        guard lines.count >= 2 else { return nil }
        return (lines.dropFirst().dropLast().map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }.joined(separator: "\n"), r)
    }

    /// The text that replaces `range` (or is inserted at the top when there was none).
    func block() -> String { fields.isEmpty ? "" : "---\n" + serialize() + "\n---\n" }
}

/// The side-panel pane that shows a note's front matter as editable fields.
final class PropertiesPanel: NSViewController, NSTextFieldDelegate {
    /// Called with the new front matter when a field is edited.
    var onWrite: ((FrontMatter) -> Void)?
    private(set) var current: FrontMatter?
    private var original = ""
    private let stack = NSStackView()
    private let note = NSTextField(wrappingLabelWithString: "")
    private let add = NSButton()
    private var rows: [Row] = []
    private var shown = false

    private final class Row {
        let key = NSTextField()
        let value = NSTextField()
        let remove = NSButton()
        let view = NSStackView()
        var isList = false
    }

    override func loadView() {
        let v = NSView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: 4, left: 12, bottom: 12, right: 12)
        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(stack)
        let sv = NSScrollView()
        sv.drawsBackground = false
        sv.hasVerticalScroller = true
        sv.autohidesScrollers = true
        sv.documentView = doc
        sv.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(sv)
        NSLayoutConstraint.activate([
            sv.topAnchor.constraint(equalTo: v.topAnchor),
            sv.bottomAnchor.constraint(equalTo: v.bottomAnchor),
            sv.leadingAnchor.constraint(equalTo: v.leadingAnchor),
            sv.trailingAnchor.constraint(equalTo: v.trailingAnchor),
            doc.leadingAnchor.constraint(equalTo: sv.contentView.leadingAnchor),
            doc.trailingAnchor.constraint(equalTo: sv.contentView.trailingAnchor),
            doc.topAnchor.constraint(equalTo: sv.contentView.topAnchor),
            stack.topAnchor.constraint(equalTo: doc.topAnchor),
            stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
        ])
        note.font = .systemFont(ofSize: 12)
        note.textColor = .tertiaryLabelColor
        add.title = "Add property"
        add.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
        add.imagePosition = .imageLeading
        add.isBordered = false
        add.font = .systemFont(ofSize: 12)
        add.contentTintColor = .secondaryLabelColor
        add.target = self
        add.action = #selector(addField)
        view = v
        show(nil)
    }

    /// Whether the user is typing in one of the fields (so an outside refresh mustn't rebuild them).
    var isEditing: Bool {
        guard let fe = view.window?.firstResponder as? NSText, let d = fe.delegate as? NSTextField else { return false }
        return rows.contains { $0.key === d || $0.value === d }
    }

    /// Shows the front matter of `text`. Skips the rebuild when nothing changed.
    func update(_ text: NSString) {
        let body = FrontMatter.split(text)?.body
        if shown, (body ?? "") == original { return }
        shown = true
        original = body ?? ""
        if let body {
            if let fm = FrontMatter.parse(body) { show(fm) } else { showRaw(body) }
        } else {
            show(nil)
        }
    }

    private func clear() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        rows = []
    }

    private func show(_ fm: FrontMatter?) {
        current = fm ?? FrontMatter()
        clear()
        if fm?.fields.isEmpty ?? true {
            note.stringValue = "No properties. Add one to start a front matter block at the top of the note."
            stack.addArrangedSubview(note)
            note.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24).isActive = true
        }
        for f in fm?.fields ?? [] { addRow(f) }
        stack.setCustomSpacing(10, after: stack.arrangedSubviews.last ?? note)
        stack.addArrangedSubview(add)
    }

    private func showRaw(_ body: String) {
        current = nil
        clear()
        note.stringValue = "This front matter uses YAML that Writer doesn't edit here. Change it in the note."
        let raw = NSTextField(wrappingLabelWithString: body)
        raw.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        raw.textColor = .secondaryLabelColor
        raw.isSelectable = true
        for x in [note, raw] {
            stack.addArrangedSubview(x)
            x.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24).isActive = true
        }
    }

    @discardableResult
    private func addRow(_ f: FrontMatter.Field) -> Row {
        let r = Row()
        if case .list = f.value { r.isList = true }
        r.key.stringValue = f.key
        r.key.placeholderString = "name"
        r.key.font = .systemFont(ofSize: 12, weight: .medium)
        r.key.textColor = .secondaryLabelColor
        r.value.placeholderString = r.isList ? "a, b, c" : "empty"
        switch f.value {
        case .text(let s): r.value.stringValue = s
        case .list(let items): r.value.stringValue = items.joined(separator: ", ")
        }
        r.value.font = .systemFont(ofSize: 12.5)
        r.value.toolTip = r.isList ? "Separate items with commas" : nil
        for t in [r.key, r.value] {
            t.isBordered = false
            t.drawsBackground = false
            t.focusRingType = .none
            t.delegate = self
            t.lineBreakMode = .byTruncatingTail
            t.cell?.usesSingleLineMode = true
        }
        r.key.widthAnchor.constraint(equalToConstant: 84).isActive = true
        r.value.setContentHuggingPriority(.defaultLow, for: .horizontal)
        r.remove.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Remove property")?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        r.remove.isBordered = false
        r.remove.contentTintColor = .tertiaryLabelColor
        r.remove.toolTip = "Remove property"
        r.remove.target = self
        r.remove.action = #selector(removeField(_:))
        r.view.orientation = .horizontal
        r.view.spacing = 8
        r.view.edgeInsets = NSEdgeInsets(top: 4, left: 4, bottom: 4, right: 4)
        r.view.wantsLayer = true
        r.view.layer?.cornerRadius = 6
        for x in [r.key, r.value, r.remove] as [NSView] { r.view.addArrangedSubview(x) }
        stack.insertArrangedSubview(r.view, at: rows.count)
        r.view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24).isActive = true
        rows.append(r)
        return r
    }

    @objc private func addField() {
        if rows.isEmpty { note.removeFromSuperview() }
        let r = addRow(.init(key: "", value: .text("")))
        view.window?.makeFirstResponder(r.key)
    }

    @objc private func removeField(_ sender: NSButton) {
        guard let i = rows.firstIndex(where: { $0.remove === sender }) else { return }
        rows[i].view.removeFromSuperview()
        rows.remove(at: i)
        commit()
    }

    func controlTextDidEndEditing(_ obj: Notification) { commit() }

    /// The fields as they now read.
    var edited: FrontMatter {
        var fm = FrontMatter()
        for r in rows {
            let key = r.key.stringValue.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ":", with: "")
            guard !key.isEmpty else { continue }
            let raw = r.value.stringValue.trimmingCharacters(in: .whitespaces)
            if r.isList || FrontMatter.listKeys.contains(key.lowercased()) {
                fm.fields.append(.init(key: key, value: .list(raw.split(separator: ",").map {
                    $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })))
            } else {
                fm.fields.append(.init(key: key, value: .text(raw)))
            }
        }
        return fm
    }

    private func commit() {
        let fm = edited
        guard fm != current else { return }
        current = fm
        original = fm.fields.isEmpty ? "" : fm.serialize()
        onWrite?(fm)
    }
}

private final class FlippedView: NSView { override var isFlipped: Bool { true } }
