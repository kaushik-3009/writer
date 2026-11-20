import Foundation

/// Note templates: Markdown files in the vault's Templates folder, with fill-ins
/// `{{title}}`, `{{date}}`, `{{time}}`, `{{longdate}}`, and `{{date:FORMAT}}` / `{{time:FORMAT}}`
/// using Obsidian's (moment.js) format tokens such as `YYYY-MM-DD` or `dddd, MMMM D`.
enum Templates {
    /// The folder the daily-note template lives in, or `Templates`.
    static var folderName: String {
        let dir = (Settings.dailyTemplate as NSString).deletingLastPathComponent
        return dir.isEmpty ? "Templates" : dir
    }

    static func folder(in vault: Vault) -> URL { vault.root.appendingPathComponent(folderName, isDirectory: true) }

    /// Template notes, by name.
    static func list(in vault: Vault) -> [URL] {
        let dir = folder(in: vault)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return names.filter { $0.lowercased().hasSuffix(".md") && !$0.hasPrefix(".") }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { dir.appendingPathComponent($0) }
    }

    static let sample = """
    ---
    date: {{date}}
    tags: [meeting]
    ---
    # {{title}}

    {{date:dddd, MMMM D}} at {{time}}

    ## Attendees
    - 

    ## Notes
    - 

    ## Actions
    - [ ] 
    """

    private static let token = try! NSRegularExpression(pattern: #"\{\{\s*(title|date|time|longdate)(?:\s*:\s*([^}]*?))?\s*\}\}"#)

    static func fill(_ text: String, title: String, date: Date = Date()) -> String {
        let ns = text as NSString
        var out = ""
        var last = 0
        for m in token.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let name = ns.substring(with: m.range(at: 1))
            let format = m.range(at: 2).location == NSNotFound ? nil : ns.substring(with: m.range(at: 2))
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            switch (name, format) {
            case ("title", _): out += title
            case ("longdate", _):
                f.locale = .current
                f.dateStyle = .full
                out += f.string(from: date)
            case (_, let fmt?) where !fmt.isEmpty:
                f.locale = .current
                f.dateFormat = dateFormat(fromMoment: fmt)
                out += f.string(from: date)
            case ("time", _):
                f.dateFormat = "HH:mm"
                out += f.string(from: date)
            default:
                f.dateFormat = "yyyy-MM-dd"
                out += f.string(from: date)
            }
            last = NSMaxRange(m.range)
        }
        out += ns.substring(from: last)
        return out
    }

    /// Converts a moment.js format (as Obsidian uses) to a DateFormatter pattern.
    static func dateFormat(fromMoment m: String) -> String {
        var out = ""
        let chars = Array(m)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "[" {   // [literal text]
                var j = i + 1
                var lit = ""
                while j < chars.count, chars[j] != "]" { lit.append(chars[j]); j += 1 }
                out += "'" + lit.replacingOccurrences(of: "'", with: "''") + "'"
                i = j + 1
                continue
            }
            var n = 1
            while i + n < chars.count, chars[i + n] == c { n += 1 }
            let run = String(repeating: c, count: n)
            switch c {
            case "Y": out += String(repeating: "y", count: n == 2 ? 2 : 4)
            case "D": out += n >= 3 ? "D" : String(repeating: "d", count: n)
            case "d": out += n >= 4 ? "EEEE" : n == 3 ? "EEE" : "e"
            case "A", "a": out += "a"
            case "M", "H", "h", "m", "s":  out += run
            case _ where c.isLetter: out += "'" + run + "'"
            case "'": out += "''"
            default: out += run
            }
            i += n
        }
        return out
    }
}
