import Foundation
import CoreServices

extension NSRange {
    init(_ location: Int, _ length: Int) { self.init(location: location, length: length) }
}

/// A folder of plain Markdown files. No database, no index on disk:
/// the file system is the source of truth, and search reads files on demand
/// (the kernel page cache keeps that fast while our own memory stays small).
final class Vault {
    struct Match {
        let url: URL
        let range: NSRange
        let snippet: String
        /// False for an unlinked mention: the note's title in plain text.
        var linked = true
    }

    /// Any [[wiki]] or [text](target) link, to keep unlinked-mention search out of them.
    private static let anyLink = try! NSRegularExpression(pattern: #"!?\[\[[^\]\n]*\]\]|\[[^\]\n]*\]\([^)\n]*\)"#)

    static let extensions: Set<String> = ["md", "markdown", "txt"]

    let root: URL
    private(set) var files: [URL] = []
    private(set) var dirs: [URL] = []
    private(set) var titles: [String] = []
    private var knownFiles = Set<String>()
    private var knownDirs = Set<String>()

    /// Called on the main queue. `structural` is true when files/folders were added, removed or renamed.
    var onChange: ((_ structural: Bool) -> Void)?

    private var stream: FSEventStreamRef?
    private var pendingStructural = false
    private var flushScheduled = false
    private let io = DispatchQueue(label: "writer.vault.io", qos: .userInitiated)
    private let lock = NSLock()
    private var searchToken = 0
    private var backlinkToken = 0

    init(root: URL) {
        // realpath, not resolvingSymlinksInPath(): the latter strips "/private", which the
        // directory enumerator and FSEvents keep, so paths would never match the root.
        let real = realpath(root.path, nil).map { p in defer { free(p) }; return String(cString: p) } ?? root.path
        self.root = URL(fileURLWithPath: real, isDirectory: true)
        rescan()
        watch()
    }

    deinit {
        if let s = stream {
            FSEventStreamStop(s)
            FSEventStreamInvalidate(s)
            FSEventStreamRelease(s)
        }
    }

    // MARK: Paths

    func relativePath(_ url: URL) -> String {
        let base = root.path.hasSuffix("/") ? root.path : root.path + "/"
        let p = url.path
        return p.hasPrefix(base) ? String(p.dropFirst(base.count)) : url.lastPathComponent
    }

    func title(_ url: URL) -> String { url.deletingPathExtension().lastPathComponent }

    func fileURL(_ path: String) -> URL { URL(fileURLWithPath: path, isDirectory: false) }

    func contains(_ url: URL) -> Bool { knownFiles.contains(url.path) }

    // MARK: Scanning

    /// Lowercased, with digit runs zero-padded, so a plain `<` sorts "Note 2" before "Note 10".
    /// Comparing these is ~100x cheaper than `compare(_:options: .numeric)` on every pair.
    static func naturalKey(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.utf8.count + 8)
        var digits = ""
        func flush() {
            if !digits.isEmpty { out += String(repeating: "0", count: max(0, 12 - digits.count)) + digits; digits = "" }
        }
        for ch in s.lowercased() {
            if ch.isASCII, ch.isNumber { digits.append(ch) } else { flush(); out.append(ch) }
        }
        flush()
        return out
    }

    /// Directory types that are bundles, not folders of notes.
    private static let packageExtensions: Set<String> = ["app", "bundle", "framework", "plugin", "pkg",
                                                         "photoslibrary", "xcodeproj", "xcworkspace", "textbundle"]

    /// Walks the vault with readdir(): d_type tells files from folders without a stat per entry,
    /// which is several times faster than FileManager's enumerator on large vaults.
    private var attachmentCache: [String: URL] = [:]

    /// Folder that pasted and dropped files go into.
    var attachmentsFolder: URL { root.appendingPathComponent("attachments", isDirectory: true) }

    /// Finds an embedded file (`![[name.png]]` or `![](path/name.png)`): next to the note, in
    /// attachments/, at the root, then in any folder of the vault.
    func attachment(_ raw: String, from note: URL?) -> URL? {
        var name = raw.removingPercentEncoding ?? raw
        if let i = name.firstIndex(where: { $0 == "|" || $0 == "#" }) { name = String(name[..<i]) }
        name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !name.hasPrefix("http://"), !name.hasPrefix("https://") else { return nil }
        let key = (note?.deletingLastPathComponent().path ?? "") + "|" + name
        if let u = attachmentCache[key] { return u }
        let fm = FileManager.default
        var candidates: [URL] = []
        if name.hasPrefix("/") { candidates.append(URL(fileURLWithPath: name)) }
        if let dir = note?.deletingLastPathComponent() { candidates.append(dir.appendingPathComponent(name)) }
        candidates += [attachmentsFolder.appendingPathComponent(name), root.appendingPathComponent(name)]
        if !name.contains("/") { candidates += dirs.map { $0.appendingPathComponent(name) } }
        for c in candidates where fm.fileExists(atPath: c.path) {
            attachmentCache[key] = c
            return c
        }
        return nil
    }

    /// Saves pasted or dropped data into attachments/ and returns the file name to link to.
    func saveAttachment(_ data: Data, named base: String, ext: String) -> String? {
        try? FileManager.default.createDirectory(at: attachmentsFolder, withIntermediateDirectories: true)
        let clean = Vault.sanitize(base).isEmpty ? "Attachment" : Vault.sanitize(base)
        var name = clean + "." + ext
        var i = 1
        while FileManager.default.fileExists(atPath: attachmentsFolder.appendingPathComponent(name).path) {
            name = "\(clean) \(i).\(ext)"; i += 1
        }
        guard FileManager.default.createFile(atPath: attachmentsFolder.appendingPathComponent(name).path, contents: data) else { return nil }
        return name
    }

    func rescan() {
        attachmentCache = [:]
        var filePaths: [String] = [], dirPaths: [String] = []
        var stack = [root.path]
        while let dir = stack.popLast() {
            guard let dp = opendir(dir) else { continue }
            defer { closedir(dp) }
            while let ent = readdir(dp) {
                let name: String = withUnsafeBytes(of: ent.pointee.d_name) { raw in
                    String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
                }
                if name.hasPrefix(".") { continue }
                let path = dir + "/" + name
                var type = Int32(ent.pointee.d_type)
                if type == DT_UNKNOWN || type == DT_LNK {
                    var st = stat()
                    guard stat(path, &st) == 0 else { continue }
                    if type == DT_LNK, st.st_mode & S_IFMT == S_IFDIR { continue } // don't follow folder links (cycles)
                    type = st.st_mode & S_IFMT == S_IFDIR ? DT_DIR : DT_REG
                }
                let ext = (name as NSString).pathExtension.lowercased()
                if type == DT_DIR {
                    if Vault.packageExtensions.contains(ext) { continue }
                    dirPaths.append(path)
                    stack.append(path)
                } else if Vault.extensions.contains(ext) {
                    filePaths.append(path)
                }
            }
        }
        let base = root.path.count + 1
        let keyed = filePaths.map { ($0, Vault.naturalKey(String($0.dropFirst(base)))) }.sorted { $0.1 < $1.1 }
        dirPaths.sort { $0.count < $1.count }
        files = keyed.map { fileURL($0.0) }
        dirs = dirPaths.map { URL(fileURLWithPath: $0, isDirectory: true) }
        titles = keyed.map { (($0.0 as NSString).lastPathComponent as NSString).deletingPathExtension }
        knownFiles = Set(filePaths)
        knownDirs = Set(dirPaths)
    }

    private func watch() {
        var ctx = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                       retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, paths, _, _ in
            guard let info else { return }
            let vault = Unmanaged<Vault>.fromOpaque(info).takeUnretainedValue()
            let list = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as NSArray
            vault.received(list.compactMap { $0 as? String })
        }
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer)
        guard let s = FSEventStreamCreate(kCFAllocatorDefault, callback, &ctx, [root.path] as CFArray,
                                          FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.15, flags) else { return }
        FSEventStreamSetDispatchQueue(s, .main)
        FSEventStreamStart(s)
        stream = s
    }

    private func received(_ paths: [String]) {
        var relevant = false
        for p in paths {
            if p.contains("/.") || p.contains(".sb-") { continue } // hidden dirs, atomic-save temp files
            relevant = true
            var isDir: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: p, isDirectory: &isDir)
            if Vault.extensions.contains((p as NSString).pathExtension.lowercased()) && !(exists && isDir.boolValue) {
                if exists != knownFiles.contains(p) { pendingStructural = true }
            } else if !exists || isDir.boolValue {
                if (exists && isDir.boolValue) != knownDirs.contains(p) { pendingStructural = true }
            }
        }
        guard relevant, !flushScheduled else { return }
        flushScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self else { return }
            self.flushScheduled = false
            let structural = self.pendingStructural
            self.pendingStructural = false
            if structural { self.rescan() }
            self.onChange?(structural)
        }
    }

    // MARK: Lookup

    /// Resolves a wiki-link target (`Note`, `folder/Note`, `Note#Heading`, `Note|alias`).
    func resolve(_ link: String) -> URL? {
        var name = link
        if let i = name.firstIndex(where: { $0 == "|" || $0 == "#" }) { name = String(name[..<i]) }
        name = name.trimmingCharacters(in: .whitespaces).lowercased()
        if name.hasSuffix(".md") { name.removeLast(3) }
        guard !name.isEmpty else { return nil }
        if name.contains("/") {
            return files.first {
                let r = (relativePath($0) as NSString).deletingPathExtension.lowercased()
                return r == name || r.hasSuffix("/" + name)
            }
        }
        return files.filter { title($0).lowercased() == name }
            .min { relativePath($0).count < relativePath($1).count }
    }

    // MARK: File operations

    static func sanitize(_ s: String) -> String {
        var out = s
        for c in [":", "\\", "*", "?", "\"", "<", ">", "|", "[", "]", "#", "^"] {
            out = out.replacingOccurrences(of: c, with: c == ":" ? "-" : "")
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }

    func createNote(named raw: String, in folder: URL, contents: String = "") -> URL? {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.lowercased().hasSuffix(".md") { name.removeLast(3) }
        let parts = name.split(separator: "/").map { Vault.sanitize(String($0)) }.filter { !$0.isEmpty }
        guard let last = parts.last else { return nil }
        var dir = folder
        for p in parts.dropLast() { dir.appendPathComponent(p, isDirectory: true) }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var url = dir.appendingPathComponent(last + ".md")
        var i = 1
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent("\(last) \(i).md"); i += 1
        }
        guard FileManager.default.createFile(atPath: url.path, contents: Data(contents.utf8)) else { return nil }
        rescan()
        return fileURL(url.path)
    }

    func createFolder(named raw: String, in folder: URL) -> URL? {
        let name = Vault.sanitize(raw.replacingOccurrences(of: "/", with: "-"))
        guard !name.isEmpty else { return nil }
        var url = folder.appendingPathComponent(name, isDirectory: true)
        var i = 1
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(name) \(i)", isDirectory: true); i += 1
        }
        do { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) } catch { return nil }
        rescan()
        return url
    }

    func rename(_ url: URL, to raw: String) throws -> URL {
        let isDir = url.hasDirectoryPath
        var name = Vault.sanitize(raw.replacingOccurrences(of: "/", with: "-"))
        if !isDir, name.lowercased().hasSuffix("." + url.pathExtension.lowercased()) {
            name = (name as NSString).deletingPathExtension
        }
        guard !name.isEmpty else { throw CocoaError(.fileWriteInvalidFileName) }
        let parent = url.deletingLastPathComponent()
        let dest = isDir ? parent.appendingPathComponent(name, isDirectory: true)
                         : fileURL(parent.appendingPathComponent(name + "." + url.pathExtension).path)
        if dest.path == url.path { return url }
        if FileManager.default.fileExists(atPath: dest.path), dest.path.lowercased() != url.path.lowercased() {
            throw CocoaError(.fileWriteFileExists)
        }
        try FileManager.default.moveItem(at: url, to: dest)
        rescan()
        return dest
    }

    /// Moves a note or folder into `folder`, keeping its name (adding a number if it's taken).
    func move(_ url: URL, into folder: URL) throws -> URL {
        let isDir = url.hasDirectoryPath
        guard folder.path != url.deletingLastPathComponent().path else { return url }
        guard !(isDir && (folder.path == url.path || folder.path.hasPrefix(url.path + "/"))) else {
            throw CocoaError(.fileWriteNoPermission)   // a folder can't go inside itself
        }
        let base = isDir ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
        let ext = isDir ? "" : "." + url.pathExtension
        var dest = folder.appendingPathComponent(base + ext, isDirectory: isDir)
        var i = 1
        while FileManager.default.fileExists(atPath: dest.path) {
            dest = folder.appendingPathComponent("\(base) \(i)" + ext, isDirectory: isDir); i += 1
        }
        try FileManager.default.moveItem(at: url, to: dest)
        rescan()
        return isDir ? dest : fileURL(dest.path)
    }

    /// Rewrites `[[old]]`, `[[old|alias]]`, `[[old#heading]]` to point at `new`. Returns files changed.
    @discardableResult
    func updateLinks(from old: String, to new: String) -> Int {
        let pattern = #"\[\[(\s*(?:[^\[\]|#\n]*/)?)"# + NSRegularExpression.escapedPattern(for: old) + #"(\s*(?:[|#][^\[\]\n]*)?\]\])"#
        guard let rx = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return 0 }
        let template = "[[$1" + NSRegularExpression.escapedTemplate(for: new) + "$2"
        var changed = 0
        for u in files {
            guard let text = Vault.read(u), text.contains("[[") else { continue }
            let out = rx.stringByReplacingMatches(in: text, range: NSRange(0, (text as NSString).length), withTemplate: template)
            if out != text, (try? out.write(to: u, atomically: true, encoding: .utf8)) != nil { changed += 1 }
        }
        return changed
    }

    static func read(_ url: URL) -> String? {
        if let s = try? String(contentsOf: url, encoding: .utf8) { return s }
        var enc = String.Encoding.utf8
        return try? String(contentsOf: url, usedEncoding: &enc)
    }

    // MARK: Search

    private func nextToken(_ keyPath: ReferenceWritableKeyPath<Vault, Int>) -> Int {
        lock.lock(); defer { lock.unlock() }
        self[keyPath: keyPath] += 1
        return self[keyPath: keyPath]
    }

    private func isCurrent(_ token: Int, _ keyPath: ReferenceWritableKeyPath<Vault, Int>) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return self[keyPath: keyPath] == token
    }

    static func snippet(_ ns: NSString, _ r: NSRange) -> String {
        let line = ns.lineRange(for: r)
        let start = max(line.location, r.location - 60)
        let end = min(NSMaxRange(line), NSMaxRange(r) + 120)
        let safe = ns.rangeOfComposedCharacterSequences(for: NSRange(start, end - start))
        var s = ns.substring(with: safe).trimmingCharacters(in: .whitespacesAndNewlines)
        if safe.location > line.location { s = "…" + s }
        if NSMaxRange(safe) < NSMaxRange(line) - 1 { s += "…" }
        return s
    }

    // MARK: Fast file scanning

    /// Lowercased UTF-8 bytes of `s`, or nil when it has non-ASCII characters (no byte prefilter then).
    private static func asciiFolded(_ s: String) -> [UInt8]? {
        let b = Array(s.utf8)
        guard !b.isEmpty, b.allSatisfy({ $0 < 128 }) else { return nil }
        return b.map { $0 >= 65 && $0 <= 90 ? $0 | 0x20 : $0 }
    }

    /// ASCII case-insensitive substring test on raw bytes. Works on UTF-8 as-is: multi-byte
    /// sequences never contain ASCII bytes, so they can't produce false hits for an ASCII needle.
    private static func containsFolded(_ hay: UnsafeRawBufferPointer, _ needle: [UInt8]) -> Bool {
        let n = needle.count, h = hay.count
        guard h >= n, let base = hay.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return false }
        return needle.withUnsafeBufferPointer { nd -> Bool in
            let first = nd[0]
            let firstUpper = first >= 97 && first <= 122 ? first - 32 : first
            var i = 0
            let last = h - n
            while i <= last {
                let c = base[i]
                if c == first || c == firstUpper {
                    var k = 1
                    while k < n {
                        var x = base[i + k]
                        if x >= 65 && x <= 90 { x |= 0x20 }
                        if x != nd[k] { break }
                        k += 1
                    }
                    if k == n { return true }
                }
                i += 1
            }
            return false
        }
    }

    /// Reads `files` in parallel batches. A file is decoded and handed to `match` only when its raw
    /// bytes contain one of `needles` (nil = no prefilter). Results keep vault order. Returns nil when
    /// `stillWanted` turns false (a newer request replaced this one).
    private static func scan(_ files: [URL], needles: [[UInt8]]?, limit: Int, stillWanted: () -> Bool,
                             match: (URL, String) -> [Match]) -> [Match]? {
        // A few workers, each reading files into one reused buffer: no allocation per file, so a
        // search over thousands of notes leaves no memory behind and doesn't pin every core.
        let workers = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount - 2))
        var out: [Match] = []
        let batch = 512
        var i = 0
        while i < files.count {
            guard stillWanted() else { return nil }
            let slice = Array(files[i..<min(i + batch, files.count)])
            var results = [[Match]](repeating: [], count: slice.count)
            results.withUnsafeMutableBufferPointer { res in
                DispatchQueue.concurrentPerform(iterations: workers) { w in
                    var buf = [UInt8](repeating: 0, count: 64 * 1024)
                    for j in stride(from: w, to: slice.count, by: workers) {
                        guard let n = readFile(slice[j].path, into: &buf), n > 0 else { continue }
                        let hit: Bool = buf.withUnsafeBytes { raw in
                            let bytes = UnsafeRawBufferPointer(rebasing: raw[0..<n])
                            return needles.map { $0.contains { containsFolded(bytes, $0) } } ?? true
                        }
                        guard hit else { continue }
                        let text = String(decoding: buf[0..<n], as: UTF8.self)
                        res[j] = match(slice[j], text)
                    }
                }
            }
            for r in results where !r.isEmpty {
                out += r
                if out.count >= limit { return Array(out.prefix(limit)) }
            }
            i += batch
        }
        return out
    }

    /// Reads a whole file into `buf` (grown if needed), returning its length.
    private static func readFile(_ path: String, into buf: inout [UInt8]) -> Int? {
        let fd = Darwin.open(path, O_RDONLY)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0 else { return nil }
        let size = Int(st.st_size)
        if size > buf.count { buf = [UInt8](repeating: 0, count: size) }
        var got = 0
        while got < size {
            let r = buf.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress! + got, size - got) }
            if r <= 0 { break }
            got += r
        }
        return got
    }

    /// Full-text, case-insensitive search. Older in-flight searches are abandoned.
    func search(_ query: String, limit: Int = 300, completion: @escaping ([Match]) -> Void) {
        let token = nextToken(\.searchToken)
        let files = self.files
        let needles = Vault.asciiFolded(query).map { [$0] }
        io.async { [weak self] in
            guard let self else { return }
            let found = Vault.scan(files, needles: needles, limit: limit,
                                   stillWanted: { self.isCurrent(token, \.searchToken) }) { u, text in
                let ns = text as NSString
                var out: [Match] = []
                var r = NSRange(0, ns.length)
                while out.count < 5 {
                    let f = ns.range(of: query, options: .caseInsensitive, range: r)
                    if f.location == NSNotFound { break }
                    out.append(Match(url: u, range: f, snippet: Vault.snippet(ns, f)))
                    r = NSRange(NSMaxRange(f), ns.length - NSMaxRange(f))
                }
                return out
            }
            guard let found else { return }
            DispatchQueue.main.async { if self.isCurrent(token, \.searchToken) { completion(found) } }
        }
    }

    /// Every match of `rx` in every note, as (note, captured target), for the link graph.
    func allLinks(_ rx: NSRegularExpression, completion: @escaping ([(URL, String)]) -> Void) {
        let files = self.files
        io.async {
            let found = Vault.scan(files, needles: nil, limit: .max, stillWanted: { true }) { u, text in
                let ns = text as NSString
                return rx.matches(in: text, range: NSRange(0, ns.length)).map { m in
                    let r = m.range(at: 1).location != NSNotFound ? m.range(at: 1) : m.range(at: 2)
                    return Match(url: u, range: r, snippet: ns.substring(with: r))
                }
            } ?? []
            let pairs = found.map { ($0.url, $0.snippet) }
            DispatchQueue.main.async { completion(pairs) }
        }
    }

    /// Notes that link to `url` via `[[Name]]` or `[text](Name.md)`.
    func backlinks(to url: URL, completion: @escaping ([Match]) -> Void) {
        let token = nextToken(\.backlinkToken)
        let name = title(url)
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        let esc = NSRegularExpression.escapedPattern(for: name)
        let enc = NSRegularExpression.escapedPattern(for: encoded)
        let pattern = #"\[\[\s*(?:[^\[\]|#\n]*/)?"# + esc + #"(?:\.md)?\s*(?:[|#][^\[\]\n]*)?\]\]"#
            + #"|\]\((?:[^()\s]*/)?(?:"# + esc + "|" + enc + #")\.md\)"#
        guard let rx = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return completion([]) }
        let files = self.files.filter { $0.path != url.path }
        // Unlinked mentions: the title as a whole word, outside any link. Very short titles are too noisy.
        let plain = name.count >= 3 ? try? NSRegularExpression(
            pattern: #"(?<![\w\[/|#])"# + esc + #"(?![\w\]])"#, options: .caseInsensitive) : nil
        // Prefilter on the name (and its %-encoded form). Non-ASCII names can't be byte-folded: no prefilter.
        var needles: [[UInt8]]? = nil
        if let a = Vault.asciiFolded(name), let b = Vault.asciiFolded(encoded) { needles = a == b ? [a] : [a, b] }
        io.async { [weak self] in
            guard let self else { return }
            let found = Vault.scan(files, needles: needles, limit: .max,
                                   stillWanted: { self.isCurrent(token, \.backlinkToken) }) { u, text in
                let ns = text as NSString
                let all = NSRange(0, ns.length)
                let linked = rx.matches(in: text, range: all).prefix(3).map {
                    Match(url: u, range: $0.range, snippet: Vault.snippet(ns, $0.range))
                }
                guard linked.isEmpty, let plain else { return linked }
                let links = Vault.anyLink.matches(in: text, range: all).map(\.range)
                return plain.matches(in: text, range: all)
                    .filter { m in !links.contains { NSIntersectionRange($0, m.range).length > 0 } }
                    .prefix(2)
                    .map { Match(url: u, range: $0.range, snippet: Vault.snippet(ns, $0.range), linked: false) }
            }
            guard let found else { return }
            DispatchQueue.main.async { if self.isCurrent(token, \.backlinkToken) { completion(found) } }
        }
    }
}
