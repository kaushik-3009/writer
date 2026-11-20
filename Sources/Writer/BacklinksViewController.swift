import AppKit

final class BacklinksViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    var onOpen: ((URL, NSRange) -> Void)?

    /// One row per linking note: its first mention, plus how many there are.
    private struct Row {
        var url: URL? = nil
        var range = NSRange(location: 0, length: 0)
        var snippet = NSAttributedString()
        var count = 0
        /// A section heading row ("Unlinked mentions") instead of a note.
        var section: String? = nil
    }
    private var rows: [Row] = []
    private let header = NSTextField(labelWithString: "Linked mentions")
    private let empty = NSTextField(wrappingLabelWithString: "No other notes link here yet.")
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private lazy var scrollTop = scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 6)

    override func loadView() {
        let v = NSView()
        header.font = .systemFont(ofSize: 12, weight: .semibold)
        header.textColor = .secondaryLabelColor
        empty.font = .systemFont(ofSize: 12)
        empty.textColor = .tertiaryLabelColor

        let col = NSTableColumn(identifier: .init("c"))
        table.addTableColumn(col)
        table.headerView = nil
        table.style = .inset
        table.usesAutomaticRowHeights = true
        table.backgroundColor = .clear
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)

        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true

        for s in [header, empty, scroll] as [NSView] {
            s.translatesAutoresizingMaskIntoConstraints = false
            v.addSubview(s)
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: v.safeAreaLayoutGuide.topAnchor, constant: 12),
            header.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 18),
            empty.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            empty.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            empty.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -18),
            scrollTop,
            scroll.leadingAnchor.constraint(equalTo: v.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: v.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: v.bottomAnchor),
        ])
        view = v
    }

    private static let wikiRx = try! NSRegularExpression(pattern: #"!?\[\[([^\[\]|\n]*\|)?([^\[\]\n]+)\]\]"#)
    private static let noiseRx = try! NSRegularExpression(pattern: #"\*\*|__|==|~~|`|^#{1,6} |^\s*[-*+] (\[[ xX]\] )?"#,
                                                          options: .anchorsMatchLines)

    /// The snippet as you'd read it in the note: link brackets and emphasis markers removed,
    /// mentions of this note highlighted.
    private static func readable(_ snippet: String, name: String) -> NSAttributedString {
        var s = snippet as NSString
        for m in wikiRx.matches(in: s as String, range: NSRange(location: 0, length: s.length)).reversed() {
            s = s.replacingCharacters(in: m.range, with: s.substring(with: m.range(at: 2))) as NSString
        }
        s = noiseRx.stringByReplacingMatches(in: s as String, range: NSRange(location: 0, length: s.length),
                                             withTemplate: "") as NSString
        let out = NSMutableAttributedString(string: s as String, attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor])
        if !name.isEmpty {
            var r = NSRange(location: 0, length: s.length)
            while true {
                let f = s.range(of: name, options: .caseInsensitive, range: r)
                if f.location == NSNotFound { break }
                out.addAttributes([.foregroundColor: NSColor.labelColor,
                                   .font: NSFont.systemFont(ofSize: 12, weight: .semibold)], range: f)
                r = NSRange(location: NSMaxRange(f), length: s.length - NSMaxRange(f))
            }
        }
        return out
    }

    func show(_ matches: [Vault.Match], linkingTo name: String) {
        func grouped(_ ms: [Vault.Match]) -> [Row] {
            var order: [String] = []
            var groups: [String: [Vault.Match]] = [:]
            for m in ms {
                if groups[m.url.path] == nil { order.append(m.url.path) }
                groups[m.url.path, default: []].append(m)
            }
            return order.map { path in
                let g = groups[path]!
                return Row(url: g[0].url, range: g[0].range, snippet: Self.readable(g[0].snippet, name: name), count: g.count)
            }
        }
        let linked = grouped(matches.filter(\.linked))
        let unlinked = grouped(matches.filter { !$0.linked })
        rows = linked
        if !unlinked.isEmpty {
            rows.append(Row(section: "Unlinked mentions  \(unlinked.count)"))
            rows += unlinked
        }
        header.stringValue = linked.isEmpty ? "Linked mentions" : "Linked mentions  \(linked.count)"
        empty.isHidden = !linked.isEmpty
        // Keep the "no links" message visible above any unlinked mentions.
        scrollTop.constant = linked.isEmpty ? 30 : 6
        table.reloadData()
    }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool { rows[row].section != nil }
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { rows[row].section == nil }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tv: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("bl")
        let r = rows[row]
        if let section = r.section {
            let sid = NSUserInterfaceItemIdentifier("blsec")
            let label = (tv.makeView(withIdentifier: sid, owner: self) as? NSTextField) ?? {
                let l = NSTextField(labelWithString: "")
                l.identifier = sid
                l.font = .systemFont(ofSize: 12, weight: .semibold)
                l.textColor = .secondaryLabelColor
                return l
            }()
            label.stringValue = section
            return label
        }
        let cell = (tv.makeView(withIdentifier: id, owner: self) as? TwoLineCell) ?? TwoLineCell(id: id, titleSize: 13, detailLines: 3)
        guard let url = r.url else { return cell }
        let title = url.deletingPathExtension().lastPathComponent
        cell.title.stringValue = r.count > 1 ? "\(title)  ·  \(r.count)" : title
        cell.detail.attributedStringValue = r.snippet
        return cell
    }

    @objc private func clicked() {
        guard rows.indices.contains(table.clickedRow) else { return }
        let r = rows[table.clickedRow]
        if let u = r.url { onOpen?(u, r.range) }
    }
}

/// Title + secondary detail, used by backlinks and the quick switcher.
final class TwoLineCell: NSTableCellView {
    let title = NSTextField(labelWithString: "")
    let detail = NSTextField(labelWithString: "")

    init(id: NSUserInterfaceItemIdentifier, titleSize: CGFloat, detailLines: Int) {
        super.init(frame: .zero)
        identifier = id
        title.font = .systemFont(ofSize: titleSize, weight: .medium)
        title.lineBreakMode = .byTruncatingTail
        detail.font = .systemFont(ofSize: titleSize - 1)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byWordWrapping
        detail.maximumNumberOfLines = detailLines
        detail.cell?.truncatesLastVisibleLine = true
        textField = title
        for f in [title, detail] {
            f.translatesAutoresizingMaskIntoConstraints = false
            f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            addSubview(f)
        }
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            title.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6),
            detail.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
            detail.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            detail.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            detail.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -6),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}
