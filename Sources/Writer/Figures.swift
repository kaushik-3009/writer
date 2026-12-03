import AppKit
import WebKit
import CryptoKit

extension Notification.Name {
    /// Posted on the main thread when a math or diagram figure finishes rendering.
    static let writerFigureRendered = Notification.Name("WriterFigureRendered")
}

extension NSAttributedString.Key {
    /// On the last line of a collapsed $$ block or ```mermaid fence: the figure's cache key.
    static let writerFigure = NSAttributedString.Key("WriterFigure")
    /// On the first character of a rendered $inline$ formula: the figure's cache key.
    static let writerInlineFigure = NSAttributedString.Key("WriterInlineFigure")
}

/// LaTeX math (MathJax) and Mermaid diagrams, rendered to images.
///
/// Both libraries are bundled (nothing is fetched from the network). They run in one hidden web view
/// that exists only while there is something to render: it is created on demand and torn down after a
/// few idle seconds, so a vault without math or diagrams never pays for it. Results are kept in memory
/// and on disk (in Caches), so reopening a note needs no web view at all.
final class FigureRenderer: NSObject, WKNavigationDelegate {
    static let shared = FigureRenderer()

    enum Kind: String { case inlineMath = "m", blockMath = "M", mermaid = "d" }

    struct Figure {
        let image: NSImage
        /// Size in points, already scaled to fit the text width.
        let size: NSSize
        /// For inline math: how far the formula extends below the text baseline.
        let descent: CGFloat
    }

    struct Request: Hashable {
        let kind: Kind
        let source: String
        let dark: Bool
        let size: CGFloat
        var key: String { "\(kind.rawValue)|\(dark ? 1 : 0)|\(Int(size * 10))|\(source)" }
    }

    /// Widest a figure is drawn, in points.
    var maxWidth: CGFloat = 640

    private let memory = NSCache<NSString, FigureBox>()
    private var failed = Set<String>()
    private var queue: [Request] = []
    private var queued = Set<String>()
    private var waiters: [String: [(Figure?) -> Void]] = [:]
    private var busy = false
    private var web: WKWebView?
    private var ready = false
    private var idle: Timer?

    private final class FigureBox { let f: Figure; init(_ f: Figure) { self.f = f } }

    private override init() {
        super.init()
        memory.totalCostLimit = 32 * 1024 * 1024
    }

    // MARK: Lookup

    /// The figure if it's ready. Otherwise schedules it (unless it failed before) and returns nil;
    /// `.writerFigureRendered` is posted when it lands.
    func figure(_ r: Request) -> Figure? {
        let key = r.key
        if let f = memory.object(forKey: key as NSString)?.f { return f }
        if failed.contains(key) { return nil }
        if let f = loadFromDisk(r) { remember(f, key); return f }
        enqueue(r, nil)
        return nil
    }

    /// True if `r` failed to render (bad TeX or diagram syntax): the source stays visible.
    func hasFailed(_ r: Request) -> Bool { failed.contains(r.key) }

    /// Renders everything in `requests`, then calls `done` (used by export and print).
    func prepare(_ requests: [Request], done: @escaping () -> Void) {
        var left = 0
        for r in requests where memory.object(forKey: r.key as NSString) == nil && !failed.contains(r.key) {
            if let f = loadFromDisk(r) { remember(f, r.key); continue }
            left += 1
            enqueue(r) { _ in left -= 1; if left == 0 { done() } }
        }
        if left == 0 { done() }
    }

    /// A cached figure by key (the key stored in `.writerFigure` attributes).
    func cached(_ key: String) -> Figure? { memory.object(forKey: key as NSString)?.f }

    private func remember(_ f: Figure, _ key: String) {
        let cost = Int(f.size.width * f.size.height * 16)   // 2x pixels, 4 bytes each
        memory.setObject(FigureBox(f), forKey: key as NSString, cost: cost)
    }

    // MARK: Queue

    private func enqueue(_ r: Request, _ waiter: ((Figure?) -> Void)?) {
        if let waiter { waiters[r.key, default: []].append(waiter) }
        guard queued.insert(r.key).inserted else { return }
        queue.append(r)
        pump()
    }

    private func pump() {
        guard !busy, !queue.isEmpty else { return }
        idle?.invalidate()
        guard let web, ready else { startWebView(); return }
        busy = true
        let r = queue.removeFirst()
        render(r, in: web) { [weak self] fig in
            guard let self else { return }
            self.busy = false
            self.queued.remove(r.key)
            if let fig {
                self.remember(fig, r.key)
                self.saveToDisk(fig, r)
            } else {
                self.failed.insert(r.key)
            }
            self.waiters.removeValue(forKey: r.key)?.forEach { $0(fig) }
            NotificationCenter.default.post(name: .writerFigureRendered, object: nil)
            if self.queue.isEmpty { self.scheduleTeardown() } else { self.pump() }
        }
    }

    private func render(_ r: Request, in web: WKWebView, done: @escaping (Figure?) -> Void) {
        let color = Self.hex(r.dark ? NSColor(white: 0.9, alpha: 1) : NSColor(white: 0.12, alpha: 1))
        let js: String
        var args: [String: Any] = ["s": r.source, "px": Double(r.size)]
        switch r.kind {
        case .inlineMath, .blockMath:
            js = "return await math(s, d, c, px)"
            args["d"] = r.kind == .blockMath
            args["c"] = color
        case .mermaid:
            js = "return await diagram(s, d, px)"
            args["d"] = r.dark
        }
        web.callAsyncJavaScript(js, arguments: args, in: nil, in: .page) { [weak self] result in
            guard let self, case .success(let any) = result, let box = any as? [String: Any],
                  let w = (box["w"] as? NSNumber)?.doubleValue, let h = (box["h"] as? NSNumber)?.doubleValue,
                  w > 0, h > 0, w < 8000, h < 8000 else { done(nil); return }
            let descent = (box["descent"] as? NSNumber)?.doubleValue ?? 0
            let c = WKSnapshotConfiguration()
            c.rect = NSRect(x: 0, y: 0, width: w, height: h)
            c.afterScreenUpdates = true
            web.takeSnapshot(with: c) { img, _ in
                guard let img else { done(nil); return }
                var size = NSSize(width: w, height: h)
                let scale = min(1, self.maxWidth / size.width)
                size = NSSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
                done(Figure(image: img, size: size, descent: descent * scale))
            }
        }
    }

    // MARK: Web view lifecycle

    static var resources: URL? {
        if let u = Bundle.main.resourceURL?.appendingPathComponent("Renderers"),
           FileManager.default.fileExists(atPath: u.appendingPathComponent("render.html").path) { return u }
        // Running from the source tree (tests, `swift run`).
        let src = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Resources/Renderers").standardized
        return FileManager.default.fileExists(atPath: src.path) ? src : nil
    }

    private func startWebView() {
        guard web == nil else { return }
        guard let dir = Self.resources else {
            // No renderer scripts: everything stays as source.
            for r in queue { failed.insert(r.key); waiters.removeValue(forKey: r.key)?.forEach { $0(nil) } }
            queue.removeAll(); queued.removeAll()
            return
        }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.suppressesIncrementalRendering = true
        let w = WKWebView(frame: NSRect(x: 0, y: 0, width: 2400, height: 4000), configuration: config)
        w.setValue(false, forKey: "drawsBackground")
        w.navigationDelegate = self
        web = w
        ready = false
        w.loadFileURL(dir.appendingPathComponent("render.html"), allowingReadAccessTo: dir)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        pump()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { teardown() }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { teardown(); pump() }

    /// Blocks navigation away from the renderer page (diagram links, for instance).
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(web != nil && !ready ? .allow : .cancel)
    }

    private func scheduleTeardown() {
        idle?.invalidate()
        idle = Timer.scheduledTimer(withTimeInterval: 8, repeats: false) { [weak self] _ in self?.teardown() }
    }

    private func teardown() {
        idle?.invalidate()
        web?.navigationDelegate = nil
        web = nil
        ready = false
        busy = false
    }

    // MARK: Disk cache

    private static let cacheDir: URL? = {
        guard let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let u = base.appendingPathComponent((Bundle.main.bundleIdentifier ?? "Writer") + "/figures", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    private func file(_ r: Request) -> URL? {
        let digest = SHA256.hash(data: Data(r.key.utf8)).map { String(format: "%02x", $0) }.joined()
        return Self.cacheDir?.appendingPathComponent(String(digest.prefix(32)) + ".png")
    }

    private func saveToDisk(_ f: Figure, _ r: Request) {
        guard let u = file(r), let tiff = f.image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        let meta = "\(f.size.width) \(f.size.height) \(f.descent)"
        DispatchQueue.global(qos: .utility).async {
            try? png.write(to: u)
            try? meta.write(to: u.appendingPathExtension("txt"), atomically: true, encoding: .utf8)
        }
    }

    private func loadFromDisk(_ r: Request) -> Figure? {
        guard let u = file(r),
              let meta = try? String(contentsOf: u.appendingPathExtension("txt"), encoding: .utf8),
              let img = NSImage(contentsOf: u) else { return nil }
        let n = meta.split(separator: " ").compactMap { Double($0) }
        guard n.count == 3 else { return nil }
        let size = NSSize(width: n[0], height: n[1])
        img.size = size
        return Figure(image: img, size: size, descent: n[2])
    }

    // MARK: Page

    static func hex(_ c: NSColor) -> String {
        let s = c.usingColorSpace(.sRGB) ?? c
        return String(format: "#%02x%02x%02x", Int(s.redComponent * 255), Int(s.greenComponent * 255), Int(s.blueComponent * 255))
    }
}
