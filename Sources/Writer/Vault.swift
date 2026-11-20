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
    }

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

    func rescan() {
        var f: [URL] = [], d: [URL] = []
        let keys: [URLResourceKey] = [.isDirectoryKey]
        if let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                  options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let u as URL in e {
                let isDir = (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir {
                    d.append(URL(fileURLWithPath: u.path, isDirectory: true))
                } else if Vault.extensions.contains(u.pathExtension.lowercased()) {
                    f.append(fileURL(u.path))
                }
            }
        }
        f.sort { relativePath($0).localizedStandardCompare(relativePath($1)) == .orderedAscending }
        d.sort { $0.path.count < $1.path.count }
        files = f
        dirs = d
        titles = f.map(title)
        knownFiles = Set(f.map(\.path))
        knownDirs = Set(d.map(\.path))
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

    /// Full-text, case- and diacritic-insensitive search. Older in-flight searches are abandoned.
    func search(_ query: String, limit: Int = 300, completion: @escaping ([Match]) -> Void) {
        let token = nextToken(\.searchToken)
        let files = self.files
        io.async { [weak self] in
            guard let self else { return }
            var out: [Match] = []
            for u in files {
                if !self.isCurrent(token, \.searchToken) { return }
                guard let text = Vault.read(u) else { continue }
                let ns = text as NSString
                var r = NSRange(0, ns.length)
                var perFile = 0
                while perFile < 5 && out.count < limit {
                    let f = ns.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: r)
                    if f.location == NSNotFound { break }
                    out.append(Match(url: u, range: f, snippet: Vault.snippet(ns, f)))
                    perFile += 1
                    r = NSRange(NSMaxRange(f), ns.length - NSMaxRange(f))
                }
                if out.count >= limit { break }
            }
            DispatchQueue.main.async { if self.isCurrent(token, \.searchToken) { completion(out) } }
        }
    }

    /// Notes that link to `url` via `[[Name]]` or `[text](Name.md)`.
    func backlinks(to url: URL, completion: @escaping ([Match]) -> Void) {
        let token = nextToken(\.backlinkToken)
        let name = title(url)
        let esc = NSRegularExpression.escapedPattern(for: name)
        let enc = NSRegularExpression.escapedPattern(for: name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name)
        let pattern = #"\[\[\s*(?:[^\[\]|#\n]*/)?"# + esc + #"(?:\.md)?\s*(?:[|#][^\[\]\n]*)?\]\]"#
            + #"|\]\((?:[^()\s]*/)?(?:"# + esc + "|" + enc + #")\.md\)"#
        guard let rx = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return completion([]) }
        let files = self.files
        let selfPath = url.path
        io.async { [weak self] in
            guard let self else { return }
            var out: [Match] = []
            for u in files where u.path != selfPath {
                if !self.isCurrent(token, \.backlinkToken) { return }
                guard let text = Vault.read(u), text.range(of: name, options: .caseInsensitive) != nil
                        || text.contains(name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name) else { continue }
                let ns = text as NSString
                for m in rx.matches(in: text, range: NSRange(0, ns.length)).prefix(3) {
                    out.append(Match(url: u, range: m.range, snippet: Vault.snippet(ns, m.range)))
                }
            }
            DispatchQueue.main.async { if self.isCurrent(token, \.backlinkToken) { completion(out) } }
        }
    }
}
