import AppKit

final class BacklinksViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    var onOpen: ((URL, NSRange) -> Void)?
    private var items: [Vault.Match] = []
    private let header = NSTextField(labelWithString: "BACKLINKS")
    private let empty = NSTextField(labelWithString: "No other notes link here.")
    private let table = NSTableView()

    override func loadView() {
        let v = NSView()
        header.font = .systemFont(ofSize: 11, weight: .semibold)
        header.textColor = .secondaryLabelColor
        empty.font = .systemFont(ofSize: 12)
        empty.textColor = .tertiaryLabelColor

        let col = NSTableColumn(identifier: .init("c"))
        table.addTableColumn(col)
        table.headerView = nil
        table.style = .inset
        table.rowHeight = 52
        table.backgroundColor = .clear
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true

        for s in [header, empty, scroll] as [NSView] {
            s.translatesAutoresizingMaskIntoConstraints = false
            v.addSubview(s)
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: v.safeAreaLayoutGuide.topAnchor, constant: 10),
            header.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 16),
            empty.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
            empty.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 4),
            scroll.leadingAnchor.constraint(equalTo: v.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: v.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: v.bottomAnchor),
        ])
        view = v
    }

    func show(_ matches: [Vault.Match]) {
        items = matches
        let files = Set(matches.map(\.url.path)).count
        header.stringValue = files == 0 ? "BACKLINKS" : "BACKLINKS · \(files)"
        empty.isHidden = !matches.isEmpty
        table.reloadData()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tv: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("bl")
        let cell = (tv.makeView(withIdentifier: id, owner: self) as? TwoLineCell) ?? TwoLineCell(id: id, titleSize: 12, detailLines: 2)
        let m = items[row]
        cell.title.stringValue = m.url.deletingPathExtension().lastPathComponent
        cell.detail.stringValue = m.snippet
        return cell
    }

    @objc private func clicked() {
        guard items.indices.contains(table.clickedRow) else { return }
        let m = items[table.clickedRow]
        onOpen?(m.url, m.range)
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
        detail.lineBreakMode = .byTruncatingTail
        detail.maximumNumberOfLines = detailLines
        detail.cell?.truncatesLastVisibleLine = true
        textField = title
        for f in [title, detail] {
            f.translatesAutoresizingMaskIntoConstraints = false
            f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            addSubview(f)
        }
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            title.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6),
            detail.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 1),
            detail.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            detail.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}
