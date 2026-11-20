import AppKit

func testUpdater() {
    check("newer minor", "\(Updater.isNewer("0.10.0", than: "0.9.1"))", "true")
    check("same", "\(Updater.isNewer("0.9.0", than: "0.9"))", "false")
    check("older", "\(Updater.isNewer("0.8.9", than: "0.9.0"))", "false")
    let json = #"{"version":"1.2.0","url":"https://writer-mac.vercel.app/download/Writer.zip","notes":"Hi"}"#
    check("manifest parses", Updater.parse(Data(json.utf8))?.version ?? "nil", "1.2.0")
    check("bad manifest", Updater.parse(Data("nope".utf8)) == nil ? "nil" : "parsed", "nil")

    // Install: a zipped app replaces the old copy, which goes to the Trash.
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent("writer-upd-\(getpid())")
    defer { try? fm.removeItem(at: dir) }
    func makeApp(_ at: URL, version: String, id: String = "local.writer.test") {
        try? fm.createDirectory(at: at.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        (["CFBundleIdentifier": id, "CFBundleShortVersionString": version] as NSDictionary)
            .write(to: at.appendingPathComponent("Contents/Info.plist"), atomically: true)
    }
    let staged = dir.appendingPathComponent("stage/Writer.app")
    makeApp(staged, version: "9.9.9")
    let zip = dir.appendingPathComponent("Writer.zip")
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    p.arguments = ["-c", "-k", "--keepParent", staged.path, zip.path]
    try? p.run(); p.waitUntilExit()
    let target = dir.appendingPathComponent("Apps/Writer.app")
    makeApp(target, version: "1.0.0")
    do {
        try Updater.install(zip: zip, replacing: target, expecting: "9.9.9", bundleID: "local.writer.test")
        let v = NSDictionary(contentsOf: target.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
        check("update installed in place", v ?? "nil", "9.9.9")
    } catch { check("update installed in place", "\(error)", "9.9.9") }
    // Wrong version or app is refused, and the installed copy is left alone.
    do {
        try Updater.install(zip: zip, replacing: target, expecting: "9.9.8", bundleID: "local.writer.test")
        check("wrong version refused", "installed", "refused")
    } catch { check("wrong version refused", "refused", "refused") }
    do {
        try Updater.install(zip: zip, replacing: target, expecting: "9.9.9", bundleID: "other.app")
        check("other app refused", "installed", "refused")
    } catch { check("other app refused", "refused", "refused") }
    check("still installed after refusals", fm.fileExists(atPath: target.path) ? "yes" : "no", "yes")
}
