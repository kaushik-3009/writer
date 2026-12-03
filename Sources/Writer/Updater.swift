import AppKit

/// Writer ▸ Check for Updates, and an optional daily check (off by default: Writer makes no
/// network requests unless you ask). Reads a small manifest from the website; if there's a newer
/// version it offers to download it, replace this copy of Writer and relaunch.
final class Updater: NSObject {
    static let shared = Updater()
    static let manifestURL = URL(string: "https://writer-mac.vercel.app/version.json")!

    struct Release: Decodable, Equatable {
        let version: String
        let url: URL
        let notes: String?
    }

    private let d = UserDefaults.standard
    /// Opt-in daily check.
    var automatic: Bool {
        get { d.bool(forKey: "checkForUpdates") }
        set { d.set(newValue, forKey: "checkForUpdates") }
    }
    private var checking = false

    static var currentVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    /// True when `a` is a later version than `b` ("0.10.0" > "0.9.1").
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    static func parse(_ data: Data) -> Release? { try? JSONDecoder().decode(Release.self, from: data) }

    /// At launch: checks at most once a day, and only if the user turned it on.
    func checkInBackgroundIfDue() {
        guard automatic else { return }
        let last = d.double(forKey: "lastUpdateCheck")
        guard Date().timeIntervalSince1970 - last > 86_400 else { return }
        check(userInitiated: false)
    }

    @objc func checkNow(_ sender: Any?) { check(userInitiated: true) }

    func check(userInitiated: Bool, manifest: URL = Updater.manifestURL) {
        guard !checking else { return }
        checking = true
        var req = URLRequest(url: manifest, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue("Writer/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { [weak self] data, _, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.checking = false
                self.d.set(Date().timeIntervalSince1970, forKey: "lastUpdateCheck")
                guard let data, let release = Self.parse(data) else {
                    if userInitiated { self.tell("Couldn't check for updates", error?.localizedDescription ?? "The update information couldn't be read.") }
                    return
                }
                guard Self.isNewer(release.version, than: Self.currentVersion) else {
                    if userInitiated { self.tell("Writer is up to date", "You have version \(Self.currentVersion), the latest.") }
                    return
                }
                if !userInitiated, self.d.string(forKey: "skippedVersion") == release.version { return }
                self.offer(release)
            }
        }.resume()
    }

    private func tell(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }

    private func offer(_ r: Release) {
        let a = NSAlert()
        a.messageText = "Writer \(r.version) is available"
        a.informativeText = "You have \(Self.currentVersion)." + (r.notes.map { "\n\n" + $0 } ?? "")
        a.addButton(withTitle: canReplaceSelf ? "Install and Relaunch" : "Download")
        a.addButton(withTitle: "Later")
        a.addButton(withTitle: "Skip This Version")
        switch a.runModal() {
        case .alertFirstButtonReturn:
            if canReplaceSelf { download(r) } else { NSWorkspace.shared.open(r.url) }
        case .alertThirdButtonReturn:
            d.set(r.version, forKey: "skippedVersion")
        default: break
        }
    }

    /// Writer can update itself in place when its folder is writable (e.g. /Applications for an admin user).
    private var canReplaceSelf: Bool {
        FileManager.default.isWritableFile(atPath: Bundle.main.bundleURL.deletingLastPathComponent().path)
            && Bundle.main.bundleURL.pathExtension == "app"
    }

    private func download(_ r: Release) {
        URLSession.shared.downloadTask(with: r.url) { file, _, error in
            // The temporary file is deleted when this returns, so move it first.
            var zip: URL?
            if let file {
                let keep = FileManager.default.temporaryDirectory.appendingPathComponent("Writer-\(r.version)-\(UUID().uuidString).zip")
                if (try? FileManager.default.moveItem(at: file, to: keep)) != nil { zip = keep }
            }
            DispatchQueue.main.async {
                guard let zip else {
                    self.tell("The download failed", error?.localizedDescription ?? "Try again later, or download Writer from its website.")
                    return
                }
                do {
                    let app = try Self.install(zip: zip, replacing: Bundle.main.bundleURL, expecting: r.version)
                    Self.relaunch(app)
                } catch {
                    self.tell("Writer couldn't update itself", error.localizedDescription + "\n\nThe new version will open in your browser instead.")
                    NSWorkspace.shared.open(r.url)
                }
            }
        }.resume()
    }

    enum InstallError: LocalizedError {
        case unzip, noApp, wrongApp(String), wrongVersion(String)
        var errorDescription: String? {
            switch self {
            case .unzip: return "The download couldn't be unpacked."
            case .noApp: return "The download didn't contain Writer."
            case .wrongApp(let id): return "The download contained a different app (\(id))."
            case .wrongVersion(let v): return "The download was version \(v), not the one expected."
            }
        }
    }

    /// Unzips `zip`, checks it holds this app at `version`, and swaps it in for `target`
    /// (the old copy goes to the Trash). Returns the installed app.
    @discardableResult
    static func install(zip: URL, replacing target: URL, expecting version: String,
                        bundleID: String = Bundle.main.bundleIdentifier ?? "io.github.kaushik-3009.writer") throws -> URL {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("writer-update-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", zip.path, work.path]
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw InstallError.unzip }
        guard let app = (try fm.contentsOfDirectory(at: work, includingPropertiesForKeys: nil)).first(where: { $0.pathExtension == "app" }),
              let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) else { throw InstallError.noApp }
        let id = info["CFBundleIdentifier"] as? String ?? "?"
        guard id == bundleID else { throw InstallError.wrongApp(id) }
        let v = info["CFBundleShortVersionString"] as? String ?? "?"
        guard v == version else { throw InstallError.wrongVersion(v) }
        if fm.fileExists(atPath: target.path) { try fm.trashItem(at: target, resultingItemURL: nil) }
        try fm.moveItem(at: app, to: target)
        return target
    }

    private static func relaunch(_ app: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", app.path]
        try? p.run()
        NSApp.terminate(nil)
    }
}
