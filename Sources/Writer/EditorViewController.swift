import AppKit

final class EditorViewController: NSViewController, NSTextViewDelegate {
    let storage = NSTextStorage()
    let highlighter: MarkdownHighlighter
    private(set) var textView: EditorTextView!
    private var scrollView: NSScrollView!
    private let placeholder = NSTextField(labelWithString: "No note open\n\n⌘O  find or create a note\n⌘N  new note")
    /// Word count: faint, bottom-right, visible only while you type.
    let tabStrip = TabStrip()
    let statusBar = StatusBar()
    /// Right-hand side of the status bar (the vault), set by the window.
    var statusSuffix = "" { didSet { updateStatus() } }

    private(set) var url: URL?
    /// The vault the open note belongs to (for images and attachments).
    weak var vault: Vault?
    private(set) var dirty = false
    private(set) var wordCount = 0
    private var savedText = ""
    private var savedMTime: Date?
    private var saveWork: DispatchWorkItem?

    var onSaved: (() -> Void)?
    var onClosed: (() -> Void)?
    /// After every edit, and whenever the cursor moves.
    var onEdited: (() -> Void)?
    var onSelectionMoved: (() -> Void)?

    init(fontSize: CGFloat) {
        highlighter = MarkdownHighlighter(theme: Theme(size: fontSize))
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = SurfaceView(Palette.chrome, blurs: true)

        // Explicit TextKit 1 stack: predictable, fast, low-memory for plain text.
        storage.delegate = highlighter
        let lm = MarkdownLayoutManager()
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
        tv.isAutomaticQuoteSubstitutionEnabled = Settings.smartTypography
        tv.isAutomaticDashSubstitutionEnabled = Settings.smartTypography
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.isAutomaticDataDetectionEnabled = false
        tv.smartInsertDeleteEnabled = false
        tv.isContinuousSpellCheckingEnabled = Settings.spellCheck
        tv.maxContentWidth = Settings.width.points
        tv.allowsDocumentBackgroundColorChange = false
        tv.drawsBackground = true
        tv.backgroundColor = Palette.editor
        tv.insertionPointColor = Palette.accent
        tv.typingAttributes = highlighter.theme.base
        highlighter.livePreview = !UserDefaults.standard.bool(forKey: "showSyntax")
        tv.startFolding { [weak self] in self?.highlighter.fences ?? [] }
        tv.vim.onModeChange = { [weak self] _ in
            self?.textView.syncVimCaret()
            self?.updateStatus()
        }
        highlighter.selection = { [weak self, weak tv] in
            guard let self, let tv, !self.untouched else { return NSRange(location: NSNotFound, length: 0) }
            return tv.selectedRange()
        }
        highlighter.visibleRange = { [weak tv] in
            guard let tv, let lm = tv.layoutManager, let tc = tv.textContainer else { return nil }
            let glyphs = lm.glyphRange(forBoundingRect: tv.visibleRect, in: tc)
            return lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        }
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
        sv.backgroundColor = Palette.editor
        sv.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(sv)

        placeholder.alignment = .center
        placeholder.textColor = .tertiaryLabelColor
        placeholder.font = .systemFont(ofSize: 13)
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(placeholder)

        let hairline = Hairline()
        for v in [hairline, statusBar] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }

        NSLayoutConstraint.activate([
            hairline.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor),
            hairline.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            hairline.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            hairline.heightAnchor.constraint(equalToConstant: 1),
            statusBar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            statusBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: StatusBar.height),
            sv.topAnchor.constraint(equalTo: hairline.bottomAnchor),
            sv.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            sv.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sv.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            placeholder.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            placeholder.centerYAnchor.constraint(equalTo: root.centerYAnchor),
        ])

        textView = tv
        tv.vimOn = Vim.enabled
        scrollView = sv
        tv.isLivePreview = { [weak self] in self?.highlighter.livePreview ?? false }
        highlighter.imageURL = { [weak self] target in
            guard let self, let vault = self.vault else { return nil }
            return vault.attachment(target, from: self.url)
        }
        tv.saveAttachment = { [weak self] data, base, ext in
            self?.vault?.saveAttachment(data, named: base, ext: ext)
        }
        tv.focusMode = UserDefaults.standard.bool(forKey: "focusMode")
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged),
                                               name: .writerSettingsChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(figureRendered),
                                               name: .writerFigureRendered, object: nil)
        tv.onAppearanceChange = { [weak self] in
            guard let self else { return }
            self.highlighter.highlightAll(self.storage)
        }
        tv.typewriter = UserDefaults.standard.bool(forKey: "typewriter")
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
        updateStatus()
        return true
    }

    func close() {
        saveNow()
        url = nil
        savedText = ""
        dirty = false
        setText("", keepSelection: false)
        showEmpty(true)
        wordCount = 0
        updateStatus()
        onClosed?()
    }

    /// The file moved (rename) — keep editing it under its new path.
    func retarget(_ newURL: URL) {
        url = newURL
        savedMTime = Self.mtime(newURL)
        updateStatus()
    }

    private func setText(_ text: String, keepSelection: Bool) {
        let sel = textView.selectedRange()
        let visible = scrollView.contentView.bounds.origin
        settingText = true
        defer { settingText = false }
        if !keepSelection { untouched = true }
        storage.beginEditing()
        textView.folds.clear()
        if textView.vimOn, !keepSelection { textView.vim.mode = .normal; textView.vim.pending = "" }
        storage.replaceCharacters(in: NSRange(0, storage.length), with: text)
        storage.endEditing()
        textView.undoManager?.removeAllActions()
        activeLines = (-1, -1)
        if keepSelection {
            let len = storage.length
            textView.setSelectedRange(NSRange(min(sel.location, len), 0))
            scrollView.contentView.scroll(to: visible)
        } else {
            textView.setSelectedRange(NSRange(0, 0))
            // The clip view sits under the toolbar; its top is -insets.top, not 0.
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: -scrollView.contentView.contentInsets.top))
            // A newly opened note eases in rather than snapping.
            if view.window?.isVisible == true, !Motion.reduced {
                textView.alphaValue = 0.25
                Motion.animate(Motion.normal) { textView.animator().alphaValue = 1 }
            }
        }
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// A formula or diagram finished rendering: restyle once the burst of renders settles.
    private var figureWork: DispatchWorkItem?
    @objc private func figureRendered() {
        figureWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.storage.length > 0 else { return }
            let sel = self.textView.selectedRanges
            self.highlighter.highlightAll(self.storage)
            self.textView.selectedRanges = sel
        }
        figureWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: w)
    }

    @objc private func settingsChanged() {
        textView.isContinuousSpellCheckingEnabled = Settings.spellCheck
        textView.isAutomaticQuoteSubstitutionEnabled = Settings.smartTypography
        textView.isAutomaticDashSubstitutionEnabled = Settings.smartTypography
        textView.maxContentWidth = Settings.width.points
        textView.vimOn = Vim.enabled
        updateStatus()
        highlighter.livePreview = !UserDefaults.standard.bool(forKey: "showSyntax")
        applyTheme(Theme(size: highlighter.theme.size))
    }

    func applyTheme(_ theme: Theme) {
        highlighter.theme = theme
        textView.typingAttributes = theme.base
        highlighter.highlightAll(storage)
    }

    var livePreview: Bool {
        get { highlighter.livePreview }
        set {
            highlighter.livePreview = newValue
            UserDefaults.standard.set(!newValue, forKey: "showSyntax")
            highlighter.highlightAll(storage)
        }
    }

    // MARK: Live preview

    /// True from opening a note until the first click or keystroke: the note shows fully rendered,
    /// even the line holding the cursor.
    private var untouched = false
    private var settingText = false

    /// First and last paragraph start of the selection the last time we restyled for it.
    private var activeLines = (first: -1, last: -1)

    /// Lines show raw Markdown only while the cursor is on them: when the selection moves to other
    /// lines, restyle the lines it left and the lines it entered.
    func textViewDidChangeSelection(_ notification: Notification) {
        onSelectionMoved?()
        guard highlighter.livePreview, !settingText else { return }
        untouched = false
        let ns = storage.mutableString
        let sel = textView.selectedRange()
        guard sel.location <= ns.length else { return }
        let first = ns.paragraphRange(for: NSRange(sel.location, 0)).location
        let last = ns.paragraphRange(for: NSRange(min(NSMaxRange(sel), ns.length), 0)).location
        guard first != activeLines.first || last != activeLines.last else { return }
        let old = activeLines
        activeLines = (first, last)
        var ranges = [NSRange(first, max(0, last - first))]
        if old.first >= 0 { ranges.append(NSRange(old.first, max(0, old.last - old.first))) }
        highlighter.refresh(storage, ranges)
    }

    /// Hidden-syntax and drawing attributes belong to existing text; never carry them into typed text.
    /// No spelling marks inside formulas, diagrams or other syntax that live preview hides.
    func textView(_ view: NSTextView, didCheckTextIn range: NSRange, types: NSTextCheckingTypes,
                  options: [NSSpellChecker.OptionKey: Any], results: [NSTextCheckingResult],
                  orthography: NSOrthography, wordCount: Int) -> [NSTextCheckingResult] {
        let ns = storage.string as NSString
        return results.filter { r in
            guard r.resultType == .spelling, NSMaxRange(r.range) <= storage.length else { return true }
            if storage.attribute(.writerHidden, at: r.range.location, effectiveRange: nil) != nil { return false }
            // Inside $math$ or a $$ block / mermaid fence, even while it is shown as source.
            let line = ns.lineRange(for: r.range)
            let text = ns.substring(with: line) as NSString
            for m in MarkdownHighlighter.inlineMath.matches(in: text as String, range: NSRange(location: 0, length: text.length))
            where NSLocationInRange(r.range.location - line.location, m.range) { return false }
            return !highlighter.fences.contains { NSLocationInRange(r.range.location, $0) }
        }
    }

    func textView(_ textView: NSTextView, shouldChangeTypingAttributes old: [String: Any],
                  toAttributes new: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
        var a = new
        NSAttributedString.Key.writerKeys.forEach { a[$0] = nil }
        if (a[.foregroundColor] as? NSColor) == NSColor.clear { a[.foregroundColor] = NSColor.textColor }
        return a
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
        onEdited?()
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
            updateStatus()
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

    private func updateStatus() {
        guard isViewLoaded else { return }
        let mode = textView.vimOn ? textView.vim.label + "    " : ""
        if let url, let vault {
            let minutes = max(1, Int((Double(wordCount) / 230).rounded()))
            statusBar.left.stringValue = vault.relativePath(url)
            statusBar.right.stringValue = mode + "\(wordCount) word\(wordCount == 1 ? "" : "s") · \(minutes) min    \(statusSuffix)"
        } else {
            statusBar.left.stringValue = ""
            statusBar.right.stringValue = mode + statusSuffix
        }
    }

    private static func mtime(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// Words are runs between spaces, tabs and line breaks. Those are single ASCII bytes in UTF-8, so
    /// walking the bytes gives the same count as walking characters, without transcoding a big note.
    static func countWords(_ s: String) -> Int {
        func count<S: Sequence>(_ bytes: S) -> Int where S.Element == UInt8 {
            var n = 0
            var inWord = false
            for b in bytes {
                if b == 32 || b == 10 || b == 9 || b == 13 {
                    inWord = false
                } else if !inWord {
                    inWord = true
                    n += 1
                }
            }
            return n
        }
        return s.utf8.withContiguousStorageIfAvailable { count($0) } ?? count(s.utf8)
    }
}
