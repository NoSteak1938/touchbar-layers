// "Choose your city", for the weather when the location is not allowed. The cities come from Open-Meteo, as the weather does:
// it gets the name typed here, or at first the city of the Mac's time zone.

import AppKit

struct City: Equatable {
    var label: String
    let lat: Double, lon: Double
    let zone: String

    // nil: no answer.
    static func read(_ data: Data?) -> [City]? {
        guard let data, let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], o["error"] == nil else { return nil }
        let found = (o["results"] as? [[String: Any]] ?? []).compactMap { r -> (City, String)? in
            guard let name = r["name"] as? String, let lat = r["latitude"] as? Double, let lon = r["longitude"] as? Double else { return nil }
            let country = r["country"] as? String, region = r["admin1"] as? String
            let long = [name, region, country].compactMap { $0 }.joined(separator: ", ")
            return (City(label: [name, country].compactMap { $0 }.joined(separator: ", "), lat: lat, lon: lon, zone: r["timezone"] as? String ?? ""), long)
        }
        // The region only where two would read the same.
        var cities: [City] = []
        for (c, long) in found {
            var c = c
            if found.filter({ $0.0.label == c.label }).count > 1 { c.label = long }
            if !cities.contains(where: { $0.label == c.label }) { cities.append(c) }
        }
        return cities
    }

    static func address(_ text: String) -> URL {
        var u = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        u.queryItems = [.init(name: "name", value: text), .init(name: "count", value: "8"), .init(name: "language", value: Locale.current.language.languageCode?.identifier ?? "en")]
        return u.url!
    }

    static func search(_ text: String, then done: @escaping ([City]?) -> Void) {
        URLSession.shared.dataTask(with: URLRequest(url: address(text), timeoutInterval: 10)) { data, _, _ in
            let cities = read(data)
            DispatchQueue.main.async { done(cities) }
        }.resume()
    }

    // "America/Sao_Paulo" -> "Sao Paulo".
    static func name(ofZone id: String) -> String? {
        let parts = id.split(separator: "/")
        return parts.count > 1 && parts[0] != "Etc" ? parts.last!.replacingOccurrences(of: "_", with: " ") : nil
    }
}

final class CityWindow: NSObject, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private static let size = NSSize(width: 380, height: 196), row: CGFloat = 26
    let window = NSWindow(contentRect: NSRect(origin: .zero, size: CityWindow.size), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
    let field = NSTextField(), list = NSTableView(), note = NSTextField(labelWithString: "")
    private let scroll = NSScrollView()
    private(set) var done: NSButton!
    private(set) var chosen: City? { didSet { done.isEnabled = chosen != nil } }
    private(set) var cities: [City] = []
    private var asked = 0   // only the last search counts
    private let search: (String, @escaping ([City]?) -> Void) -> Void
    private let finish: (City?) -> Void   // nil: none chosen

    init(zone: String = TimeZone.current.identifier, search: @escaping (String, @escaping ([City]?) -> Void) -> Void = City.search, finish: @escaping (City?) -> Void) {
        self.search = search
        self.finish = finish
        super.init()
        window.title = "Choose your city"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        let title = NSTextField(labelWithString: "Choose your city")
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        let text = NSTextField(labelWithString: "For the weather on the Touch Bar.\nYou can change it later in the menu bar.")
        text.textColor = .secondaryLabelColor
        field.delegate = self
        field.placeholderString = "Type a city"
        field.bezelStyle = .roundedBezel
        field.controlSize = .large
        field.setAccessibilityLabel("City")
        note.textColor = .secondaryLabelColor
        note.font = .systemFont(ofSize: 11)
        list.addTableColumn(NSTableColumn())
        list.headerView = nil
        list.rowHeight = CityWindow.row
        list.intercellSpacing = .zero
        list.style = .inset
        list.backgroundColor = .clear
        list.refusesFirstResponder = true
        list.dataSource = self
        list.delegate = self
        list.target = self
        list.action = #selector(clicked)
        list.setAccessibilityLabel("Cities")
        scroll.documentView = list
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.isHidden = true
        let skip = NSButton(title: "Skip", target: self, action: #selector(skipped))
        skip.keyEquivalent = "\u{1b}"
        done = NSButton(title: "Done", target: self, action: #selector(accepted))
        done.keyEquivalent = "\r"
        done.isEnabled = false
        let v = window.contentView!
        let top: NSView.AutoresizingMask = [.minYMargin], bottom: NSView.AutoresizingMask = [.maxYMargin]
        for (c, r, m) in [(title, NSRect(x: 20, y: 152, width: 340, height: 20), top), (text, NSRect(x: 20, y: 112, width: 340, height: 34), top), (field, NSRect(x: 22, y: 74, width: 336, height: 28), top),
                          (note, NSRect(x: 20, y: 53, width: 340, height: 15), top), (scroll, NSRect(x: 12, y: 52, width: 356, height: 18), NSView.AutoresizingMask.height),
                          (skip, NSRect(x: 190, y: 16, width: 84, height: 30), bottom), (done!, NSRect(x: 276, y: 16, width: 84, height: 30), bottom)] as [(NSView, NSRect, NSView.AutoresizingMask)] {
            c.frame = r
            c.autoresizingMask = m
            v.addSubview(c)
        }
        window.initialFirstResponder = field
        // The suggestion, unless something is typed before it comes.
        if let name = City.name(ofZone: zone) {
            look(for: name) { [weak self] in
                guard let self, self.field.stringValue.isEmpty, let c = self.cities.first(where: { $0.zone == zone }) else { return }
                self.pick(c)
            }
        }
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
    }

    private func look(for text: String, then: @escaping () -> Void) {
        asked += 1
        let n = asked
        search(text) { [weak self] found in
            guard let self, n == self.asked else { return }
            self.cities = found ?? []
            self.note.stringValue = found == nil ? "No connection. Type again to retry." : self.cities.isEmpty ? "No city with this name." : ""
            then()
        }
    }

    // The list goes between the field and the buttons, and the window makes room for it.
    private func open(_ opened: Bool) {
        let rows = opened ? cities.count : 0
        scroll.isHidden = rows == 0
        list.reloadData()
        if rows > 0 { list.selectRowIndexes([0], byExtendingSelection: false); list.scrollRowToVisible(0) }
        var f = window.frame
        let height = CityWindow.size.height + (rows == 0 ? 0 : CGFloat(min(rows, 5)) * CityWindow.row + 2)
        f.origin.y += f.height - height
        f.size.height = height
        window.setFrame(f, display: true)
    }

    private func pick(_ c: City) {
        asked += 1
        field.stringValue = c.label
        chosen = c
        open(false)
    }

    func controlTextDidChange(_ n: Notification) {
        chosen = nil
        note.stringValue = ""
        asked += 1
        let text = field.stringValue.trimmingCharacters(in: .whitespaces), mine = asked
        guard text.count > 1 else { open(false); return }
        // A moment after the last key, not at each one.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, mine == self.asked else { return }
            self.look(for: text) { [weak self] in self?.open(true) }
        }
    }

    // The arrows go through the list while the field keeps the cursor, and Return takes the city.
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        guard !scroll.isHidden else { return false }
        switch s {
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUp(_:)):
            let i = min(max(list.selectedRow + (s == #selector(NSResponder.moveDown(_:)) ? 1 : -1), 0), cities.count - 1)
            list.selectRowIndexes([i], byExtendingSelection: false)
            list.scrollRowToVisible(i)
        case #selector(NSResponder.insertNewline(_:)): if cities.indices.contains(list.selectedRow) { pick(cities[list.selectedRow]) }
        default: return false
        }
        return true
    }
    @objc private func clicked() { if cities.indices.contains(list.clickedRow) { pick(cities[list.clickedRow]) } }

    func numberOfRows(in t: NSTableView) -> Int { scroll.isHidden ? 0 : cities.count }
    func tableView(_ t: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { LitRow() }
    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSTableCellView(), text = NSTextField(labelWithString: cities[row].label)
        text.lineBreakMode = .byTruncatingTail
        text.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(text)
        cell.textField = text
        NSLayoutConstraint.activate([text.leadingAnchor.constraint(equalTo: cell.leadingAnchor), text.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor),
                                     text.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
        return cell
    }

    @objc private func skipped() { window.close(); finish(nil) }
    @objc private func accepted() { guard let chosen else { return }; window.close(); finish(chosen) }
}

// Blue although the cursor is in the field.
private final class LitRow: NSTableRowView {
    override var isEmphasized: Bool { get { true } set {} }
}
