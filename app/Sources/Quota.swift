// Limits indicator: reads the Node collector's cache (~/Library/Caches/touch-bar-ai-sidekick/quota.json).
// Same rules as in lib/quota-core.mjs: ~ and gray for stale data, N/A if there is no data. Never show 100% in place of missing data.

import AppKit

struct QuotaWindow: Decodable {
    let id: String
    let label: String
    let minutes: Double?
    let remainingPercent: Double
    let resetsAt: String?
}

struct QuotaProvider: Decodable {
    let windows: [QuotaWindow]?
    let fetchedAt: String?
    let error: String?
}

struct QuotaCache: Decodable {
    let providers: [String: QuotaProvider]?
}

enum QuotaLogic {
    // Only data older than 30 minutes counts as stale. A single failed poll does not turn the tile gray:
    // we show the last known value until it is too old.
    static let staleAfter: TimeInterval = 30 * 60

    static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    static let isoPlain = ISO8601DateFormatter()
    static func date(_ s: String?) -> Date? { s.flatMap { iso.date(from: $0) ?? isoPlain.date(from: $0) } }

    private static var last: (at: Date, cache: QuotaCache?)?
    static func load() -> QuotaCache? {
        guard let at = (try? FileManager.default.attributesOfItem(atPath: Paths.quota.path))?[.modificationDate] as? Date else { return nil }
        if let last, last.at == at { return last.cache }
        let cache = (try? Data(contentsOf: Paths.quota)).flatMap { try? JSONDecoder().decode(QuotaCache.self, from: $0) }
        last = (at, cache)
        return cache
    }

    static func isStale(_ p: QuotaProvider?, now: Date = Date()) -> Bool {
        guard let p, let w = p.windows, !w.isEmpty, let f = date(p.fetchedAt) else { return true }
        return now.timeIntervalSince(f) > staleAfter
    }

    // The demo runs through many values: the same number of digits, so nothing beside them moves.
    static var steady = false
    static func percent(_ used: Double) -> String {
        let s = "\(Int(used.rounded()))%"
        return steady && s.count < 3 ? "\u{2007}" + s : s
    }

    static func duration(_ t: TimeInterval?) -> String {
        guard let t else { return "—" }
        if t <= 0 { return "0m" }
        let total = Int((t / 60).rounded(.up))
        let d = total / 1440, h = (total % 1440) / 60, m = total % 60
        if d > 0 { return h > 0 ? "\(d)d \(h)h" : "\(d)d" }
        if h > 0 { return m > 0 || steady ? "\(h)h \(String(format: "%02d", m))m" : "\(h)h" }
        return "\(m)m"
    }
}

// One gray for everything on the tile.
let tileGray = NSColor(white: 1, alpha: 0.6)

// One font for every text on the bar: SF Mono, or SF Sans (digits stay the same width), chosen in the menu.
let sansFontKey = "sansFont"
func uiFont(_ size: CGFloat) -> NSFont {
    UserDefaults.standard.bool(forKey: sansFontKey)
        ? .monospacedDigitSystemFont(ofSize: size, weight: .regular)
        : .monospacedSystemFont(ofSize: size, weight: .regular)
}
var tileFont: NSFont { uiFont(12) }

// Bar showing what is used.
final class BarView: NSView {
    var fraction: CGFloat = 0 { didSet { if oldValue != fraction { needsDisplay = true } } }
    var fill: NSColor = .systemGreen { didSet { if oldValue != fill { needsDisplay = true } } }

    // Pace marker: share of the window already elapsed (the bar shows what is used).
    var marker: CGFloat? { didSet { if oldValue != marker { needsDisplay = true } } }

    override var intrinsicContentSize: NSSize { NSSize(width: 44, height: 2.69) }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0, dy: (bounds.height - 2.69) / 2)
        NSColor(white: 1, alpha: 0.30).setFill()
        NSBezierPath(roundedRect: r, xRadius: 1.345, yRadius: 1.345).fill()
        var f = r
        f.size.width = max(0, min(1, fraction)) * r.width
        if f.width > 0 {
            fill.setFill()
            NSBezierPath(roundedRect: f, xRadius: 1.345, yRadius: 1.345).fill()
        }
        if let m = marker {
            let x = r.minX + max(0, min(1, m)) * r.width
            let tick = NSRect(x: x - 0.75, y: bounds.midY - 5, width: 1.5, height: 10)
            NSColor.black.setFill()
            tick.insetBy(dx: -1.2, dy: 0).fill()
            NSColor(white: 1, alpha: 0.8).setFill()
            NSBezierPath(roundedRect: tick, xRadius: 0.75, yRadius: 0.75).fill()
        }
    }
}

// Two grays: the percentage (the tile's), and the rest of the text at the lowest readable contrast on black (4.6:1).
let timeGray = NSColor(white: 1, alpha: 0.46)
private let dashGray = NSColor(white: 1, alpha: 0.33)

// One limit window: "7d  23%  ▬▬▬  1d 15h".
final class WindowView: NSStackView {
    let label = NSTextField(labelWithString: "")
    let percent = NSTextField(labelWithString: "")
    let bar = BarView()
    let reset = NSTextField(labelWithString: "")
    private(set) var alarm = false   // above 80% used

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        orientation = .horizontal
        spacing = 5
        alignment = .centerY
        label.font = tileFont
        label.textColor = timeGray
        percent.font = tileFont
        percent.textColor = tileGray
        reset.font = tileFont
        reset.textColor = timeGray
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.widthAnchor.constraint(equalToConstant: 44).isActive = true
        bar.heightAnchor.constraint(equalToConstant: 20).isActive = true
        [label, percent, bar, reset].forEach { addArrangedSubview($0) }
    }
    required init?(coder: NSCoder) { fatalError() }

    func setIfChanged(_ f: NSTextField, _ s: String) { if f.stringValue != s { f.stringValue = s } }

    func update(_ w: QuotaWindow, stale: Bool, now: Date) {
        let resetAt = QuotaLogic.date(w.resetsAt)
        let expired = resetAt.map { $0 <= now } ?? false
        let dim = stale || expired
        setIfChanged(label, w.label)
        setIfChanged(percent, "\(dim ? "~" : "")\(QuotaLogic.percent(100 - w.remainingPercent))")
        bar.fraction = CGFloat((100 - w.remainingPercent) / 100)
        if !dim, let at = resetAt, let min = w.minutes, min > 0 {
            bar.marker = CGFloat(1 - at.timeIntervalSince(now) / (min * 60))
        } else {
            bar.marker = nil
        }
        // Above 80% used, the number and the bar turn red. Stale data raises no alarm.
        let above = !dim && 100 - w.remainingPercent > 80
        if above != alarm { alarm = above; dissolve(self) }
        bar.fill = alarm ? .systemRed : dim ? .systemGray : tileGray
        percent.textColor = alarm ? .systemRed : tileGray
        setIfChanged(reset, expired ? "—" : QuotaLogic.duration(resetAt.map { $0.timeIntervalSince(now) }))
    }
}

// All windows of one provider. Updated in place, not recreated, so there is no flicker.
final class QuotaView: NSStackView {
    let provider: String
    private var rows: [WindowView] = []
    private let na = NSTextField(labelWithString: "N/A")
    // The last window's place (7d): the activity indicator borrows it.
    private var lastSlot: FadeSlot?
    private var lastRest: NSView?
    private var lastDash: DividerView?
    private var activityView: ActivityView?
    private var activity = ActivityState.idle
    private var approval: NSView?   // or the word of a call
    private var call: CallState?
    private var context: ContextUse?
    private var tasks = 0
    private let contextView = ContextView()
    private var weekAlarm: Bool { rows.count > 1 && rows.last?.alarm == true }

    init(provider: String) {
        self.provider = provider
        super.init(frame: .zero)
        orientation = .horizontal
        spacing = 14
        alignment = .centerY
        na.font = tileFont
        na.textColor = tileGray
        let swipe = NSPanGestureRecognizer(target: self, action: #selector(swiped(_:)))
        swipe.allowedTouchTypes = .direct
        addGestureRecognizer(swipe)
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func swiped(_ g: NSPanGestureRecognizer) {
        if g.state == .ended, abs(g.translation(in: self).x) > 20 { _ = turn(at: g) }
    }

    func update(_ cache: QuotaCache?, now: Date = Date()) {
        let p = cache?.providers?[provider]
        // The last numbers stay in the cache, but nothing renews them until the user signs in again.
        let signedOut = p?.error == "not_signed_in"
        let wins = signedOut ? [] : p?.windows ?? []
        if wins.isEmpty {
            let text = signedOut ? L("Sign in to Claude Code") : "N/A"
            if na.stringValue != text { na.stringValue = text; na.textColor = signedOut ? .systemOrange : tileGray }
            if rows.count > 0 || na.superview == nil {
                arrangedSubviews.forEach { $0.removeFromSuperview() }
                rows = []
                lastSlot = nil
                lastDash = nil
                addArrangedSubview(na)
                // Without usage data the approve buttons still need their place.
                let empty = NSView()
                lastSlot = FadeSlot(empty)
                lastRest = empty
                addArrangedSubview(lastSlot!)
                activityView = nil
                show(activity, approval: approval, call: call, context: context, tasks: tasks)
            }
            return
        }
        if na.superview != nil { na.removeFromSuperview() }
        if rows.count != wins.count {
            arrangedSubviews.forEach { $0.removeFromSuperview() }
            rows = wins.map { _ in WindowView() }
            for (i, r) in rows.enumerated() {
                if i > 0 {
                    if i == rows.count - 1 {
                        let divider = DividerView(accent: Provider.accent(provider))
                        lastDash = divider
                        addArrangedSubview(divider)
                    } else {
                        let dash = NSTextField(labelWithString: "|")
                        dash.font = tileFont
                        dash.textColor = dashGray
                        addArrangedSubview(dash)
                    }
                }
                if i > 0, i == rows.count - 1 {
                    let slot = FadeSlot(r)
                    lastSlot = slot
                    lastRest = r
                    addArrangedSubview(slot)
                } else {
                    addArrangedSubview(r)
                }
            }
            if rows.count == 1 {
                let empty = NSView()
                lastSlot = FadeSlot(empty)
                lastRest = empty
                addArrangedSubview(lastSlot!)
            }
            activityView = nil
            show(activity, approval: approval, call: call, context: context, tasks: tasks)
        }
        let stale = QuotaLogic.isStale(p, now: now)
        for (r, w) in zip(rows, wins) { r.update(w, stale: stale, now: now) }
    }

    func show(_ state: ActivityState, approval buttons: NSView?, call: CallState?, context: ContextUse?, tasks: Int) {
        activity = state
        self.tasks = tasks
        approval = buttons
        self.call = call
        self.context = context
        // The divider takes the accent color while the assistant works, and turns into a pulsing dot while it drives the screen.
        if let call { lastDash?.mode = call.muted ? .muted : call.connecting ? .controlling : .call } else {
            switch state {
            case .working(let word, _): lastDash?.mode = word == Activity.controlling ? .controlling : .working
            case .waiting: lastDash?.mode = .working
            default: lastDash?.mode = .rest
            }
        }
        guard let slot = lastSlot, let week = lastRest else { return }
        // A pending request, or a call, comes before whatever the assistant is doing.
        if let buttons { slot.show(buttons); return }
        if state == .idle {
            activityView = nil
            contextView.update(context)
            slot.show(restPage() == .context ? contextView : week)
            return
        }
        let view = activityView?.kind == ActivityView.kind(state) ? activityView! : ActivityView(state, accent: Provider.accent(provider))
        view.update(state, tasks: tasks)
        activityView = view
        slot.show(view)
    }
}

// Both assistants at rest, side by side: the first limit of each (5h). A tap on one shows its whole meter.
final class PairView: NSStackView {
    private let windows = Provider.all.map { _ in WindowView() }
    let halves: [TapView]

    init(choose: @escaping (String) -> Void) {
        halves = zip(Provider.all, windows).map { p, w in
            let row = NSStackView(views: [ProviderIcon(p), w])
            row.spacing = 8
            return TapView(content: row, onTap: { choose(p) }, onLong: refreshQuota)
        }
        super.init(frame: .zero)
        orientation = .horizontal
        alignment = .centerY
        spacing = 10   // and 4 inside each half
        for v in [halves[0], DividerView(accent: Provider.accent("claude")), halves[1]] { addArrangedSubview(v) }
    }
    required init?(coder: NSCoder) { fatalError() }

    static func ready(_ cache: QuotaCache?) -> Bool {
        Provider.all.allSatisfy { p in cache?.providers?[p].map { $0.error != "not_signed_in" && $0.windows?.isEmpty == false } ?? false }
    }

    func update(_ cache: QuotaCache?, now: Date = Date()) {
        for (p, v) in zip(Provider.all, windows) {
            guard let data = cache?.providers?[p], let w = data.windows?.first else { continue }
            v.update(w, stale: QuotaLogic.isStale(data, now: now), now: now)
        }
    }
}

// The last place of the meter is a carousel of two pages, changed with a tap or a swipe while the assistant rests.
extension QuotaView {
    enum Page: String { case week, context }
    private static let saved = "meterPage"
    static var demoPage: Page?
    static var chosen: Page {
        get { demoPage ?? UserDefaults.standard.string(forKey: saved).flatMap(Page.init) ?? .week }
        set { if demoPage != nil { demoPage = newValue } else { UserDefaults.standard.set(newValue.rawValue, forKey: saved) } }
    }
    // Kept here, not in the view: the meter has one view with the icon and one without.
    private static var notices: [String: Notice] = [:]
    static func forgetNotices() { notices = [:] }
    static var noticeShown: Bool { notices.values.contains { $0.showing() } }

    private func alarm(_ p: Page) -> String? {
        p == .context ? (context?.alarm == true ? context?.session : nil) : (weekAlarm ? "week" : nil)
    }

    // The chosen page, or for 5 s the other one when it has an alarm.
    private func restPage() -> Page {
        // Codex does not tell how full the context is.
        guard provider == "claude" else { return .week }
        let chosen = QuotaView.chosen, other: Page = chosen == .week ? .context : .week
        QuotaView.notices[provider + chosen.rawValue, default: Notice()].dismiss(alarm(chosen))
        let shown = QuotaView.notices[provider + other.rawValue, default: Notice()].shows(alarm(other), visible: window != nil && !isHiddenOrHasHiddenAncestor)
        return shown ? other : chosen
    }

    // True when the tap or swipe was meant for the carousel.
    func turn(at g: NSGestureRecognizer) -> Bool {
        guard provider == "claude", activity == .idle, approval == nil, let slot = lastSlot,
              g.location(in: self).x > slot.frame.minX - spacing else { return false }
        let now = restPage()
        QuotaView.chosen = now == .week ? .context : .week
        QuotaView.notices[provider + now.rawValue, default: Notice()].dismiss(alarm(now))
        show(activity, approval: nil, call: nil, context: context, tasks: tasks)
        return true
    }
}

// Right corner, a carousel with no indicator: tap or swipe to change.
//   0: "27°  14:25"   1: "dom. 27 de dez.  14:25", as in the Mac's menu bar.
//   2: today's forecast. Without a place for the weather there is only the time and the date.
// Holding it for 1 s shows a button that calls Claude and the gear of the settings; holding it again hides them.
// During a call the corner has the microphone and the button that hangs up.
final class MiniStatusView: NSView {
    private static let pages = 3, callPage = 3
    private static let savedCall = "miniStatusCall"
    private let press: (CallPress) -> Void
    private var call: CallState?
    private var rest = 0                  // the page before the call
    private var changed = Date.distantPast
    let micButton = CallButton(), mainButton = CallButton()
    private static let saved = "miniStatusPage"
    private var page = 0
    private var hasWeather = true
    private let clock = NSTextField(labelWithString: "")
    private let temp = NSTextField(labelWithString: "")
    private let date = NSTextField(labelWithString: "")
    private let sky = NSImageView()
    private let now = NSTextField(labelWithString: "")
    private let range = NSTextField(labelWithString: "")
    private let drop = NSImageView()
    private let rain = NSTextField(labelWithString: "")
    private var skyName = ""
    private lazy var views = [NSStackView(views: [temp, clock]), NSStackView(views: [date]), NSStackView(views: [sky, now, range, drop, rain]), NSStackView(views: [micButton, mainButton])]
    private lazy var slot = FadeSlot(views[page], duration: 0.1)
    private let formatter: DateFormatter = { let f = DateFormatter(); f.locale = .autoupdatingCurrent; return f }()
    private let day: DateFormatter = { let f = DateFormatter(); f.locale = .autoupdatingCurrent; f.setLocalizedDateFormatFromTemplate("EEEdMMM"); return f }()

    init(press: @escaping (CallPress) -> Void) {
        self.press = press
        super.init(frame: .zero)
        page = savedPage
        micButton.press = { [weak self] in if let self { showPress(self.micButton); press(self.call == nil ? .dial : .mic) } }
        // The gear answers by changing color.
        mainButton.press = { [weak self] in if let self { if self.call == nil { press(.menu) } else { showPress(self.mainButton); press(.end) } } }
        drawButtons()
        for f in [temp, clock, date, range, rain] { f.textColor = tileGray }
        for v in views { v.spacing = 14; v.alignment = .centerY }
        now.textColor = NSColor(white: 1, alpha: 0.92)
        drop.image = MiniStatusView.symbol("drop.fill", 9, NSColor(white: 1, alpha: 0.38), L("rain"))
        views[2].spacing = 6
        views[3].spacing = 8
        views[2].setCustomSpacing(14, after: now)
        views[2].setCustomSpacing(6, after: range)
        views[2].setCustomSpacing(3, after: drop)
        addSubview(slot)
        NSLayoutConstraint.activate([
            slot.leadingAnchor.constraint(equalTo: leadingAnchor),
            slot.trailingAnchor.constraint(equalTo: trailingAnchor),
            slot.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 30),
        ])
        let tap = NSClickGestureRecognizer(target: self, action: #selector(tapped(_:)))
        let swipe = NSPanGestureRecognizer(target: self, action: #selector(swiped(_:)))
        let hold = NSPressGestureRecognizer(target: self, action: #selector(holding(_:)))
        hold.minimumPressDuration = 1
        for g in [tap, swipe, hold] as [NSGestureRecognizer] { g.allowedTouchTypes = .direct; addGestureRecognizer(g) }
        restyle()
    }
    required init?(coder: NSCoder) { fatalError() }

    // What the menu can change.
    func restyle() {
        for f in [temp, clock, date, now] { f.font = tileFont }
        for f in [range, rain] { f.font = uiFont(10) }
        formatter.setLocalizedDateFormatFromTemplate(Prefs.clock24 ? "Hmm" : "hmma")
        update(MonitorData.load())
    }

    // With the menu open the gear is lit, and it is the only thing that works here.
    var menuOpen = false { didSet { drawButtons() } }

    var canDial: Bool { page == MiniStatusView.callPage && call == nil }

    private var savedPage: Int {
        let d = UserDefaults.standard
        return d.bool(forKey: MiniStatusView.savedCall) ? MiniStatusView.callPage : d.integer(forKey: MiniStatusView.saved) % MiniStatusView.pages
    }

    @objc private func holding(_ g: NSPressGestureRecognizer) {
        guard g.state == .began else { return }
        letGo()
        guard call == nil, !menuOpen else { return }   // a call keeps its buttons
        UserDefaults.standard.set(page != MiniStatusView.callPage, forKey: MiniStatusView.savedCall)
        show(page: nil)
        log("call button: \(canDial ? "shown" : "hidden")")
        press(.shown)
    }

    // Forgets the finger that is on the bar, so its release is not a tap and the next hold starts clean. Without this, a release
    // that never arrives (the content changes under the finger, a notice opens) left the next touches waiting for it.
    private func letGo() {
        DispatchQueue.main.async { self.gestureRecognizers.forEach { $0.isEnabled = false; $0.isEnabled = true } }
    }
    // The touch belongs to the corner, which stays, and not to the texts and buttons that come and go in it.
    override func hitTest(_ p: NSPoint) -> NSView? { super.hitTest(p) == nil ? nil : self }

    @objc private func tapped(_ g: NSGestureRecognizer) {
        if page != MiniStatusView.callPage { turn(1); return }
        // The button that calls turns into the microphone, and the gear into the one that hangs up: a second tap must not reach them.
        guard Date().timeIntervalSince(changed) > 0.7 else { return }
        let hit = { (v: NSView) in v.bounds.insetBy(dx: -4, dy: -2).contains(g.location(in: v)) }
        guard let b = hit(mainButton) ? mainButton : !menuOpen && hit(micButton) ? micButton : nil else { return }
        // After the touch is over: a notice opened from inside it left the holds waiting for its end forever.
        DispatchQueue.main.async {
            b.press()
            self.letGo()
        }
    }

    // A call brings its buttons, wherever it was started; after it the corner goes back to what it was showing.
    func update(call c: CallState?) {
        guard c != call else { return }
        let was = call
        call = c
        if (was == nil) != (c == nil) {
            changed = Date()
            if c != nil { rest = page; page = MiniStatusView.callPage } else { page = rest }
        }
        // On its way out it keeps its look.
        if page == MiniStatusView.callPage { drawButtons() }
        slot.show(views[page])
    }

    func drawButtons() {
        micButton.show(mic: call)
        mainButton.show(main: call, menuOpen: menuOpen)
        micButton.setAccessibilityElement(!menuOpen)
    }

    @objc private func swiped(_ g: NSPanGestureRecognizer) {
        let x = g.translation(in: self).x
        if g.state == .ended, abs(x) > 20 { turn(x < 0 ? 1 : -1) }
    }

    private func turn(_ step: Int) {
        guard page != MiniStatusView.callPage else { return }
        let pages = hasWeather ? MiniStatusView.pages : 2
        page = (page + step + pages) % pages
        UserDefaults.standard.set(page, forKey: MiniStatusView.saved)
        slot.show(views[page])
    }

    // For the demo: shows a page without remembering it.
    func show(page n: Int?) {
        if call != nil { rest = n ?? savedPage; return }
        page = n ?? savedPage
        if page == MiniStatusView.callPage { drawButtons() }
        slot.show(views[page])
    }

    func tick(now: Date = Date()) {
        let s = formatter.string(from: now)
        if clock.stringValue != s { clock.stringValue = s }
        let d = day.string(from: now).replacingOccurrences(of: ",", with: "") + "  " + s
        if date.stringValue != d { date.stringValue = d }
    }

    private static func symbol(_ name: String, _ size: CGFloat, _ color: NSColor, _ label: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: label)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .regular).applying(.init(paletteColors: [color])))
    }

    // Open-Meteo weather codes.
    private static func skySymbol(code: Int, day: Bool) -> String {
        switch code {
        case 0, 1: return day ? "sun.max.fill" : "moon.fill"
        case 2: return day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 51...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    private func degrees(_ field: MonitorField?) -> String {
        guard let c = field?.value else { return "—" }
        return "\(Int(Measurement(value: c, unit: UnitTemperature.celsius).converted(to: Prefs.fahrenheit ? .fahrenheit : .celsius).value.rounded()))°"
    }

    func update(_ data: [String: MonitorField]) {
        tick()
        hasWeather = data["tempC"]?.value != nil
        temp.isHidden = !hasWeather
        if !hasWeather, page == 2 { page = 0; slot.show(views[page]) }
        let t = degrees(data["tempC"])
        if temp.stringValue != t { temp.stringValue = t; now.stringValue = t }
        let r = "↑\(degrees(data["maxC"])) ↓\(degrees(data["minC"]))"
        if range.stringValue != r { range.stringValue = r }
        let p = data["rain"]?.value.map { "\(Int($0.rounded()))%" } ?? "—"
        if rain.stringValue != p { rain.stringValue = p }
        let name = MiniStatusView.skySymbol(code: Int(data["weatherCode"]?.value ?? 3), day: data["isDay"]?.value != 0)
        if name != skyName { skyName = name; sky.image = MiniStatusView.symbol(name, 13, NSColor(white: 1, alpha: 0.92), L("sky")) }
    }
}
