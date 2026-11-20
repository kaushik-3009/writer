import AppKit

final class EditorViewController: NSViewController, NSTextViewDelegate {
    let storage = NSTextStorage()
    let highlighter: MarkdownHighlighter
    private(set) var textView: EditorTextView!
    private var scrollView: NSScrollView!
    private let placeholder = NSTextField(labelWithString: "No note open\n\n⌘O  find or create a note\n⌘N  new note")

    private(set) var url: URL?
    private(set) var dirty = false
    private(set) var wordCount = 0
    private var savedText = ""
    private var savedMTime: Date?
    private var saveWork: DispatchWorkItem?

    var onSaved: (() -> Void)?
    var onClosed: (() -> Void)?

    init(fontSize: CGFloat) {
        highlighter = MarkdownHighlighter(theme: Theme(size: fontSize))
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = NSView()

        // Explicit TextKit 1 stack: predictable, fast, low-memory for plain text.
        storage.delegate = highlighter
        let lm = NSLayoutManager()
        lm.allowsNonContiguousLayout = true
        storage.addLayoutManager(lm)
        let tc = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        tc.widthTracksTextView = true
        lm.addTextContainer(tc)

        let tv = EditorTextView(frame: .zero, textContainer: tc)
        tv.delegate = self
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.isAutomaticDataDetectionEnabled = false
        tv.smartInsertDeleteEnabled = false
        tv.isContinuousSpellCheckingEnabled = true
        tv.allowsDocumentBackgroundColorChange = false
        tv.drawsBackground = true
        tv.backgroundColor = .textBackgroundColor
        tv.insertionPointColor = .controlAccentColor
        tv.typingAttributes = highlighter.theme.base
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.minSize = .zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)

        let sv = NSScrollView()
        sv.documentView = tv
        sv.hasVerticalScroller = true
        sv.autohidesScrollers = true
        sv.borderType = .noBorder
        sv.drawsBackground = true
        sv.backgroundColor = .textBackgroundColor
        sv.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(sv)

        placeholder.alignment = .center
        placeholder.textColor = .tertiaryLabelColor
        placeholder.font = .systemFont(ofSize: 13)
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(placeholder)

        NSLayoutConstraint.activate([
            sv.topAnchor.constraint(equalTo: root.topAnchor),
            sv.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sv.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sv.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            placeholder.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            placeholder.centerYAnchor.constraint(equalTo: root.centerYAnchor),
        ])

        textView = tv
        scrollView = sv
        view = root
        showEmpty(true)
    }

    private func showEmpty(_ empty: Bool) {
        scrollView.isHidden = empty
        placeholder.isHidden = !empty
        textView.isEditable = !empty
    }

    // MARK: Open / close

    @discardableResult
    func open(_ url: URL) -> Bool {
        if url.path == self.url?.path { return true }
        saveNow()
        guard let text = Vault.read(url) else { NSSound.beep(); return false }
        self.url = url
        savedText = text
        savedMTime = Self.mtime(url)
        dirty = false
        setText(text, keepSelection: false)
        showEmpty(false)
        view.window?.makeFirstResponder(textView)
        wordCount = Self.countWords(text)
        return true
    }

    func close() {
        saveNow()
        url = nil
        savedText = ""
        dirty = false
        setText("", keepSelection: false)
        showEmpty(true)
        onClosed?()
    }

    /// The file moved (rename) — keep editing it under its new path.
    func retarget(_ newURL: URL) {
        url = newURL
        savedMTime = Self.mtime(newURL)
    }

    private func setText(_ text: String, keepSelection: Bool) {
        let sel = textView.selectedRange()
        let visible = scrollView.contentView.bounds.origin
        storage.beginEditing()
        storage.replaceCharacters(in: NSRange(0, storage.length), with: text)
        storage.endEditing()
        textView.undoManager?.removeAllActions()
        if keepSelection {
            let len = storage.length
            textView.setSelectedRange(NSRange(min(sel.location, len), 0))
            scrollView.contentView.scroll(to: visible)
        } else {
            textView.setSelectedRange(NSRange(0, 0))
            // The clip view sits under the toolbar; its top is -insets.top, not 0.
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: -scrollView.contentView.contentInsets.top))
        }
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    func applyTheme(_ theme: Theme) {
        highlighter.theme = theme
        textView.typingAttributes = theme.base
        highlighter.highlightAll(storage)
    }

    // MARK: Navigation within the note

    func reveal(_ range: NSRange) {
        let r = NSIntersectionRange(range, NSRange(0, storage.length))
        textView.setSelectedRange(r)
        textView.scrollRangeToVisible(r)
        if r.length > 0 { textView.showFindIndicator(for: r) }
        view.window?.makeFirstResponder(textView)
    }

    func revealHeading(_ heading: String) {
        let pattern = #"^#{1,6}[ \t]+"# + NSRegularExpression.escapedPattern(for: heading.trimmingCharacters(in: .whitespaces)) + #"[ \t]*$"#
        guard let rx = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines, .caseInsensitive]),
              let m = rx.firstMatch(in: storage.string, range: NSRange(0, storage.length)) else { return }
        reveal(m.range)
    }

    // MARK: Saving

    func textDidChange(_ notification: Notification) {
        dirty = true
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    func saveNow() {
        saveWork?.cancel()
        saveWork = nil
        guard dirty, let url else { return }
        let text = storage.string
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            savedText = text
            savedMTime = Self.mtime(url)
            dirty = false
            wordCount = Self.countWords(text)
            onSaved?()
        } catch {
            NSLog("Writer: failed to save \(url.path): \(error)")
        }
    }

    /// Picks up edits made by other apps (sync tools, git, other editors).
    func reloadFromDiskIfNeeded() {
        guard let url else { return }
        guard FileManager.default.fileExists(atPath: url.path) else {
            if !dirty { close() }
            return
        }
        let m = Self.mtime(url)
        guard m != savedMTime, !dirty, let disk = Vault.read(url) else { return }
        savedMTime = m
        if disk != savedText {
            savedText = disk
            setText(disk, keepSelection: true)
            wordCount = Self.countWords(disk)
            onSaved?()
        }
    }

    private static func mtime(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    static func countWords(_ s: String) -> Int {
        var count = 0
        var inWord = false
        for u in s.utf16 {
            if u == 32 || u == 10 || u == 9 || u == 13 {
                inWord = false
            } else if !inWord {
                inWord = true
                count += 1
            }
        }
        return count
    }
}
