// The settings, drawn over the whole bar: text only, with the line that separates 5h from 7d between the items.
// Opened and closed by the gear at the right corner. Always in English, like the rest of the design.
import AppKit

// What the user chose in the menu; until then, what the Mac uses.
enum Prefs {
    private static func flag(_ key: String, _ mac: @autoclosure () -> Bool) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? mac() }
    static var fahrenheit: Bool {
        get { flag("fahrenheit", UnitTemperature(forLocale: .autoupdatingCurrent, usage: .weather) == .fahrenheit) }
        set { UserDefaults.standard.set(newValue, forKey: "fahrenheit") }
    }
    static var clock24: Bool {
        get { flag("clock24", DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .autoupdatingCurrent)?.contains("a") == false) }
        set { UserDefaults.standard.set(newValue, forKey: "clock24") }
    }
    static var sans: Bool {
        get { UserDefaults.standard.bool(forKey: sansFontKey) }
        set { UserDefaults.standard.set(newValue, forKey: sansFontKey) }
    }
    static var autostart: Bool {
        get { flag("autostart", true) }
        set { UserDefaults.standard.set(newValue, forKey: "autostart") }
    }
}

// "Font Mono": the name in gray, the value lighter. Its frame is the whole touch area, up to the lines at its sides.
final class MenuItemView: NSView {
    var name = "", value = "", note = ""
    var room = ""        // the longest text it can show, so nothing moves on a tap
    var centered = false, dimmed = false, plain = false
    var textX: CGFloat = 0
    var press: (() -> Void)?
    var hold: (() -> Void)?
    private var fill: CGFloat = 0, started = Date(), timer: Timer?

    convenience init(_ name: String = "", _ value: String, note: String = "", room: String = "", dimmed: Bool = false, press: (() -> Void)? = nil) {
        self.init(frame: .zero)
        (self.name, self.value, self.note, self.room, self.dimmed, self.press) = (name, value, note, room, dimmed, press)
    }

    private func size(_ s: String) -> CGFloat { s.isEmpty ? 0 : s == "‹" ? backArrow.size.width : (s as NSString).size(withAttributes: [.font: tileFont]).width }
    private var textWidth: CGFloat { (name.isEmpty ? 0 : size(name) + (name == "‹" ? 7 : 6)) + size(value) + (note.isEmpty ? 0 : size(note) + 6) }
    var width: CGFloat { max(textWidth, size(room)) }

    func attach() {
        wantsLayer = true
        setAccessibilityElement(true)
        setAccessibilityRole(press == nil && hold == nil ? .staticText : .button)
        setAccessibilityLabel([name == "‹" ? "Back from" : name, value, note].filter { !$0.isEmpty }.joined(separator: " "))
        if press != nil {
            let g = NSClickGestureRecognizer(target: self, action: #selector(tapped))
            g.allowedTouchTypes = .direct
            addGestureRecognizer(g)
        }
        if hold != nil {
            let g = NSPressGestureRecognizer(target: self, action: #selector(holding(_:)))
            g.allowedTouchTypes = .direct
            g.minimumPressDuration = 0.05
            addGestureRecognizer(g)
        }
    }

    // After the touch is over: the tap can take this view off the bar.
    @objc private func tapped() { showPress(self); DispatchQueue.main.async { self.press?() } }
    override func accessibilityPerformPress() -> Bool {
        guard let act = press ?? hold else { return false }
        act()
        return true
    }

    @objc private func holding(_ g: NSGestureRecognizer) {
        switch g.state {
        case .began:
            started = Date()
            timer = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.show(fill: min(1, Date().timeIntervalSince(self.started)))
                if self.fill >= 1 { self.timer?.invalidate(); self.hold?() }
            }
        case .ended, .cancelled, .failed:
            timer?.invalidate()
            show(fill: 0)
        default: break
        }
    }
    func show(fill f: CGFloat) { fill = f; needsDisplay = true }
    override func viewDidMoveToWindow() { if window == nil { timer?.invalidate(); fill = 0 } }

    override func draw(_ dirty: NSRect) {
        write(red: false)
        guard fill > 0, let g = NSGraphicsContext.current?.cgContext else { return }
        let r = NSRect(x: start, y: 0, width: textWidth * fill, height: bounds.height)
        g.saveGState(); g.clip(to: r)
        NSColor.black.setFill(); r.fill()
        write(red: true)
        g.restoreGState()
    }
    private var start: CGFloat { centered ? textX + (width - textWidth) / 2 : textX }
    private func write(red: Bool) {
        let label = NSColor(white: 1, alpha: 0.46), font = tileFont
        var x = start
        let put = { (s: String, c: NSColor) in
            guard !s.isEmpty else { return }
            if s == "‹" { backArrow.draw(at: NSPoint(x: x, y: self.bounds.midY - backArrow.size.height / 2), from: .zero, operation: .sourceOver, fraction: 1); x += self.size(s) + 7; return }
            (s as NSString).draw(at: NSPoint(x: x, y: self.bounds.midY - font.capHeight / 2 + font.descender), withAttributes: [.font: font, .foregroundColor: red ? .systemRed : c])
            x += self.size(s) + 6
        }
        put(name, label)
        put(value, dimmed ? label : plain ? tileGray : NSColor(white: 1, alpha: 0.9))
        put(note, label)
    }
}

// The limits at the left and the corner at the right. The menu covers all but the gear, which is the corner's own.
final class MainView: NSView {
    static let width: CGFloat = 621, gear: CGFloat = 561   // all the room the Control Strip leaves, and where the gear starts in it
    var left: NSView { didSet { oldValue.removeFromSuperview(); place(left, leadingAnchor.constraint(equalTo: left.leadingAnchor)) } }

    init(left: NSView, right: NSView) {
        self.left = left
        super.init(frame: NSRect(x: 0, y: 0, width: MainView.width, height: 30))
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: MainView.width).isActive = true
        heightAnchor.constraint(equalToConstant: 30).isActive = true
        place(left, leadingAnchor.constraint(equalTo: left.leadingAnchor))
        place(right, trailingAnchor.constraint(equalTo: right.trailingAnchor))
    }
    required init?(coder: NSCoder) { fatalError() }

    private func place(_ v: NSView, _ side: @autoclosure () -> NSLayoutConstraint) {
        v.translatesAutoresizingMaskIntoConstraints = false
        addSubview(v)
        NSLayoutConstraint.activate([side(), v.centerYAnchor.constraint(equalTo: centerYAnchor)])
    }
    func cover(with menu: NSView) { addSubview(menu) }
}

final class MenuView: NSView {
    static let width = MainView.gear - 8
    private static let page = "https://github.com/NoSteak1938/touch-bar-ai-sidekick"
    enum Update: CaseIterable { case ask, checking, latest, new, offline }

    var onQuit: () -> Void = {}, onAutostart: (Bool) -> Void = { _ in }
    private let scroll = NSScrollView(), row = MenuLines(), edges = CAGradientLayer()
    private(set) var changed = false      // what is under the menu must be drawn again
    private(set) var inAbout = false
    private(set) var items: [MenuItemView] = []
    private(set) var gap: CGFloat = 0
    private(set) var update = Update.ask
    private var latest = ""
    static var version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    static var stage = Bundle.main.object(forInfoDictionaryKey: "SidekickStage") as? String ?? ""   // apart: macOS and the check for updates want only numbers
    static var name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? ""

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: MenuView.width, height: 30))
        wantsLayer = true
        scroll.frame = bounds
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        scroll.hasVerticalScroller = false
        scroll.verticalScrollElasticity = .none
        scroll.documentView = row
        addSubview(scroll)
        edges.startPoint = CGPoint(x: 0, y: 0.5); edges.endPoint = CGPoint(x: 1, y: 0.5)
        edges.frame = bounds
        edges.locations = [0, 22 / MenuView.width, 1 - 22 / MenuView.width, 1].map { NSNumber(value: Double($0)) }
        layer?.mask = edges
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        build()
    }
    required init?(coder: NSCoder) { fatalError() }

    // An edge with more behind it fades out.
    private(set) var more = (left: false, right: false)
    @objc private func moved() {
        let x = scroll.contentView.bounds.minX
        more = (x > 1, x < row.frame.width - MenuView.width - 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        edges.colors = [more.left ? NSColor.clear : .white, .white, .white, more.right ? NSColor.clear : .white].map(\.cgColor)
        CATransaction.commit()
    }
    func slide(to x: CGFloat) { scroll.contentView.scroll(to: NSPoint(x: x, y: 0)); moved() }

    private func change(_ set: @escaping () -> Void) -> () -> Void { { [weak self] in set(); self?.changed = true; self?.build() } }
    private func open(_ path: String) -> () -> Void { { URL(string: MenuView.page + path).map { _ = NSWorkspace.shared.open($0) } } }

    private func settings() -> [MenuItemView] {
        let quit = MenuItemView("", "Quit", note: "(hold)")
        quit.hold = { [weak self] in self?.onQuit() }
        return [
            MenuItemView("Font", Prefs.sans ? "Sans" : "Mono", press: change { Prefs.sans.toggle() }),
            MenuItemView("Temp", Prefs.fahrenheit ? "°F" : "°C", press: change { Prefs.fahrenheit.toggle() }),
            MenuItemView("Time", Prefs.clock24 ? "24h" : "12h", press: change { Prefs.clock24.toggle() }),
            MenuItemView("Autostart", Prefs.autostart ? "on" : "off", room: "Autostart off", dimmed: !Prefs.autostart, press: change { [weak self] in Prefs.autostart.toggle(); self?.onAutostart(Prefs.autostart) }),
            MenuItemView("", "About", press: { [weak self] in self?.show(about: true) }),
            quit,
        ]
    }

    private func about() -> [MenuItemView] {
        let version = MenuItemView("", [MenuView.name, MenuView.version, MenuView.stage].filter { !$0.isEmpty }.joined(separator: " "))
        version.plain = true
        let check = { [weak self] in self?.check() ?? () }
        let u: MenuItemView
        switch update {
        case .ask: u = MenuItemView("", "Check for updates", press: check)
        case .checking: u = MenuItemView("", "Checking…", dimmed: true)
        case .latest: u = MenuItemView("", "Up to date", dimmed: true, press: check)
        case .new: u = MenuItemView("\(latest) is out", "Get", press: open("/releases/latest"))
        case .offline: u = MenuItemView("Offline", "Retry", press: check)
        }
        u.room = "Check for updates"
        u.centered = true
        return [
            MenuItemView("‹", "About", press: { [weak self] in self?.show(about: false) }),
            version, u,
            MenuItemView("", "How to use", press: open("#gestures")),
            MenuItemView("", "GitHub", press: open("")),
            MenuItemView("", "Report a bug", press: open("/issues/new/choose")),
            MenuItemView("", "Credits", press: open("#credits")),
        ]
    }

    func show(about: Bool) { inAbout = about; update = .ask; dissolve(self); build(); slide(to: 0) }

    // Asks GitHub for the last version published, only on a tap.
    private func check() {
        show(update: .checking)
        var ask = URLRequest(url: URL(string: "https://api.github.com/repos/NoSteak1938/touch-bar-ai-sidekick/releases/latest")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        ask.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: ask) { [weak self] data, answer, _ in
            let (u, tag) = MenuView.read(status: (answer as? HTTPURLResponse)?.statusCode, data, current: MenuView.version)
            DispatchQueue.main.async {
                guard let self, self.inAbout, self.update == .checking else { return }
                self.latest = tag
                self.show(update: u)
            }
        }.resume()
    }
    static func read(status: Int?, _ data: Data?, current: String) -> (Update, String) {
        if status == 404 { return (.latest, "") }   // nothing published yet
        guard status == 200, let data, let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let name = o["tag_name"] as? String else { return (.offline, "") }
        let tag = name.hasPrefix("v") ? String(name.dropFirst()) : name
        return (tag.compare(current, options: .numeric) == .orderedDescending ? .new : .latest, tag)
    }
    func show(update u: Update) { update = u; build() }

    private func build() {
        row.subviews.forEach { $0.removeFromSuperview() }
        items = inAbout ? about() : settings()
        let widths = items.map(\.width), gaps = CGFloat(items.count - 1), sum = widths.reduce(0, +), left: CGFloat = 4, side: CGFloat = 12
        // The same space between all of them, over the whole width. When that is too tight the row slides, with
        // the space that leaves an item cut near its middle at the edge, so that one sees there is more.
        gap = (MenuView.width - left - side - sum) / gaps
        if gap < 24 {
            gap = stride(from: CGFloat(24), through: 34, by: 0.5).min { cut($0, widths, left) < cut($1, widths, left) }!
        }
        let whole = max(MenuView.width, left + sum + gap * gaps + side)
        var x = left
        var lines: [CGFloat] = []
        for (i, v) in items.enumerated() {
            // Each one is touched up to the lines at its sides.
            let from = i == 0 ? 0 : x - gap / 2, to = i == items.count - 1 ? whole : x + v.width + gap / 2
            v.textX = x - from
            v.frame = NSRect(x: from, y: 0, width: to - from, height: 30)
            v.attach()
            row.addSubview(v)
            if i < items.count - 1 { lines.append(to) }
            x += v.width + gap
        }
        row.lines = lines
        row.frame = NSRect(x: 0, y: 0, width: whole, height: 30)
        moved()
    }

    // How far from its middle the edge cuts an item; 1 when it cuts none.
    private func cut(_ gap: CGFloat, _ widths: [CGFloat], _ left: CGFloat) -> CGFloat {
        var x = left
        for w in widths {
            if x < MenuView.width, x + w > MenuView.width { return abs((MenuView.width - x) / w - 0.5) }
            x += w + gap
        }
        return 1
    }
}

// The lines between the items.
final class MenuLines: NSView {
    var lines: [CGFloat] = [] { didSet { needsDisplay = true } }
    override func draw(_ dirty: NSRect) {
        NSColor(white: 1, alpha: 0.33).setFill()
        for x in lines { NSBezierPath(roundedRect: NSRect(x: x - 0.75, y: bounds.midY - 6.5, width: 1.5, height: 13), xRadius: 0.75, yRadius: 0.75).fill() }
    }
}
