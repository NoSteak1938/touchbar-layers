// Draws the README's pictures with the app's own views and made-up numbers. The pictures of the states (state-*.png) are not made here.
// Run: swiftc $(ls app/Sources/*.swift | grep -v main.swift) docs/make-screens/main.swift -o /tmp/screens && /tmp/screens docs/screens -AppleLanguages '(en)' -AppleLocale en_GB
import AppKit
_ = NSApplication.shared
NSApp.appearance = NSAppearance(named: .darkAqua)
let out = CommandLine.arguments[1]
let keys = [sansFontKey, "fahrenheit", "clock24", "autostart", "miniStatusPage", "miniStatusCall", "meterPage"]
keys.forEach(UserDefaults.standard.removeObject)
Prefs.fahrenheit = false; Prefs.clock24 = true
MenuView.name = "Touch Bar AI Sidekick"; MenuView.version = "0.6.0"; MenuView.stage = "beta"

// MARK: made-up numbers
let clock = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 14, minute: 25))!
func win(_ id: String, _ used: Double, _ left: Double) -> QuotaWindow {
    QuotaWindow(id: id, label: id, minutes: id == "5h" ? 300 : 10080, remainingPercent: 100 - used, resetsAt: QuotaLogic.iso.string(from: Date().addingTimeInterval(left * 60 + 20 - 60)))
}
func numbers(_ five: Double = 42, left: Double = 119) -> QuotaCache {
    let at = QuotaLogic.iso.string(from: Date())
    return QuotaCache(providers: ["claude": QuotaProvider(windows: [win("5h", five, left), win("7d", 18, 5040)], fetchedAt: at, error: nil),
                                  "codex": QuotaProvider(windows: [win("5h", 12, 250), win("7d", 31, 7860)], fetchedAt: at, error: nil)])
}
let weather = ["tempC": 21.0, "maxC": 24, "minC": 16, "rain": 30, "weatherCode": 2, "isDay": 1].mapValues { MonitorField(value: $0) }

// MARK: the app's views
func row(_ v: [NSView], _ gap: CGFloat) -> NSStackView { let r = NSStackView(views: v); r.spacing = gap; r.alignment = .centerY; return r }
func window(_ used: Double, _ left: Double = 119) -> WindowView { let v = WindowView(); v.update(win("5h", used, left), stale: false, now: Date()); return v }
func meter(_ p: String = "claude", _ state: ActivityState = .idle, buttons: NSView? = nil, call: CallState? = nil) -> QuotaView {
    let v = QuotaView(provider: p); v.update(numbers()); v.show(state, approval: buttons, call: call, context: nil, tasks: 1); return v
}
struct Whole { let view: NSView, back: NSView, meter: QuotaView }
func whole(_ p: String = "claude", _ state: ActivityState = .idle, buttons: NSView? = nil) -> Whole {
    let back = row([NSImageView(image: backArrow), ProviderIcon(p)], 7), m = meter(p, state, buttons: buttons)
    return Whole(view: row([back, m], 14), back: back, meter: m)
}
func pair() -> PairView { let v = PairView { _ in }; v.update(numbers()); return v }
func approve(_ word: String) -> NSView {
    let v = Approvals().makeView() as! NSStackView
    (v.arrangedSubviews[0] as! NSTextField).stringValue = word
    return v
}
var corners: [MiniStatusView] = []
func corner(_ page: Int = 0, call: CallState? = nil) -> MiniStatusView {
    let c = MiniStatusView { _ in }; c.show(page: page); if call != nil { c.update(call: call) }; corners.append(c); return c
}
func bar(_ left: NSView, _ c: MiniStatusView, menu: MenuView? = nil) -> MainView {
    let b = MainView(left: TapView(content: left), right: TapView(content: c))
    if let menu { c.menuOpen = true; b.left.isHidden = true; c.micButton.alphaValue = 0; b.cover(with: menu) }
    return b
}

// MARK: drawing
let stage = NSWindow(contentRect: NSRect(x: -9000, y: -9000, width: 900, height: 60), styleMask: .borderless, backing: .buffered, defer: false)
stage.orderFrontRegardless()
func live<V: NSView>(_ v: V) -> V { v.translatesAutoresizingMaskIntoConstraints = false; stage.contentView!.addSubview(v); return v }   // on a window: what fades or wipes in gets there
let paper = NSColor(srgbRed: 24 / 255, green: 24 / 255, blue: 26 / 255, alpha: 1), blue = NSColor(srgbRed: 70 / 255, green: 134 / 255, blue: 236 / 255, alpha: 1)
enum Side { case left, center }
func write(_ s: String, _ x: CGFloat, _ y: CGFloat, title: Bool, _ side: Side = .left) {
    let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: title ? 14 : 12.5, weight: title ? .semibold : .regular), .foregroundColor: NSColor(white: 1, alpha: title ? 0.96 : 0.6)]
    (s as NSString).draw(at: NSPoint(x: side == .center ? x - (s as NSString).size(withAttributes: a).width / 2 : x, y: y), withAttributes: a)
}
func caption(_ title: String, _ lines: [String], _ x: CGFloat, _ y: CGFloat, _ side: Side = .left) {
    write(title, x, y, title: true, side)
    for (i, l) in lines.enumerated() { write(l, x, y + 20 + CGFloat(i) * 18, title: false, side) }
}
func tile(_ r: NSRect) { NSColor.black.setFill(); NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill() }
// The view at any size, as sharp as the picture. Coordinates go down, as in the page.
func place(_ v: NSView, x: CGFloat, midY: CGFloat, _ k: CGFloat) {
    let s = v.bounds.size
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(ceil(s.width * k * 2)), pixelsHigh: Int(ceil(s.height * k * 2)), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = s
    v.cacheDisplay(in: v.bounds, to: rep)
    let i = NSImage(size: s); i.addRepresentation(rep)
    i.draw(in: NSRect(x: x, y: midY - s.height * k / 2, width: s.width * k, height: s.height * k), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
}
func line(_ x: CGFloat, _ a: CGFloat, _ b: CGFloat) { blue.setFill(); NSRect(x: x - 0.75, y: min(a, b), width: 1.5, height: abs(b - a)).fill() }
// Around a part, with the same room at every side of the bar: `pad` beside what it holds, and all of them equally tall.
func box(_ part: NSRect, in bar: NSRect, pad: CGFloat, margin: CGFloat) -> NSRect {
    let r = NSRect(x: part.minX - pad, y: bar.minY + margin, width: part.width + 2 * pad, height: bar.height - 2 * margin), radius = r.height * 0.27
    blue.setStroke(); let p = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius); p.lineWidth = 1.5; p.stroke()
    return r
}
func symbol(_ n: String, _ size: CGFloat, _ color: NSColor, _ x: CGFloat, _ y: CGFloat) {
    draw(NSImage(systemSymbolName: n, accessibilityDescription: nil)!.withSymbolConfiguration(.init(pointSize: size, weight: .regular).applying(.init(paletteColors: [color])))!, x, y)
}
func draw(_ i: NSImage, _ x: CGFloat, _ y: CGFloat, _ k: CGFloat = 1) {
    i.draw(in: NSRect(x: x - i.size.width * k / 2, y: y - i.size.height * k / 2, width: i.size.width * k, height: i.size.height * k), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
}
// Where a part of a view ends up on the page.
func spot(_ part: NSView, in v: NSView, x: CGFloat, midY: CGFloat, _ k: CGFloat) -> NSRect {
    let r = part.convert(part.bounds, to: v)
    return NSRect(x: x + r.minX * k, y: midY - v.bounds.height * k / 2 + (v.isFlipped ? r.minY : v.bounds.height - r.maxY) * k, width: r.width * k, height: r.height * k)
}
final class Page: NSView {
    let paint: () -> Void
    init(height: CGFloat, _ paint: @escaping () -> Void) { self.paint = paint; super.init(frame: NSRect(x: 0, y: 0, width: 840, height: height)) }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func draw(_ r: NSRect) { paper.setFill(); bounds.fill(); paint() }
}
var pages: [(String, CGFloat, () -> Void)] = []
func page(_ name: String, _ height: CGFloat, _ paint: @escaping () -> Void) { pages.append((name, height, paint)) }

// Small bars with the explanation at the right.
func list(_ name: String, width: CGFloat, k: CGFloat = 1.9, right: Bool = false, _ rows: [(NSView, String, String)]) {
    rows.forEach { _ = live($0.0) }
    page(name, 20 + CGFloat(rows.count) * 75) {
        for (i, (v, title, sub)) in rows.enumerated() {
            let t = NSRect(x: 24, y: 14 + CGFloat(i) * 75, width: width, height: 69)
            tile(t)
            place(v, x: right ? t.maxX - 18 - v.bounds.width * k : t.minX + 18, midY: t.midY, k)
            caption(title, [sub], t.maxX + 30, t.midY - 19)
        }
    }
}
// Whole bars, each under its own step. The parts to touch are outlined.
func steps(_ name: String, _ rows: [(String, String, NSView, [NSView])]) {
    rows.forEach { _ = live($0.2) }
    page(name, 14 + CGFloat(rows.count) * 116) {
        for (i, (title, sub, v, parts)) in rows.enumerated() {
            let y = 18 + CGFloat(i) * 116, t = NSRect(x: 24, y: y + 46, width: 792, height: 52), k: CGFloat = 1.22, x = t.minX + 16
            caption(title, [sub], t.minX, y)
            tile(t)
            place(v, x: x, midY: t.midY, k)
            for p in parts { _ = box(spot(p, in: v, x: x, midY: t.midY, k), in: t, pad: 5, margin: 4) }
        }
    }
}

// MARK: the pictures
do {
    let v = live(bar(pair(), corner()))
    page("both", 96) { tile(NSRect(x: 24, y: 24, width: 792, height: 48)); place(v, x: 40, midY: 48, 1.22) }
}
do {
    let p = pair(), a = whole(), b = whole()
    steps("views", [("1. Both open: the two side by side", "The 5h limit of each. Tap the one you want", bar(p, corner()), p.halves.map { $0.subviews[0] }),
                    ("2. One of them: the whole meter", "Its 5h and 7d limits. Tap it to open the app", bar(a.view, corner()), [a.meter]),
                    ("3. Tap the arrow", "And you are back to the two", bar(b.view, corner()), [b.back])])
}
do {
    let w = whole(), rest = bar(pair(), corner()), ask = approve("Run")
    let asking = whole("claude", .working(word: "Running", seconds: 12), buttons: ask)
    steps("approve", [("1. It works", "The bar shows the one that is working, what it does and for how long", bar(whole("claude", .working(word: "Reading", seconds: 8)).view, corner()), []),
                      ("2. It asks", "✓ allows it once, ✕ denies it. Or answer on screen, as always", bar(asking.view, corner()), [ask]),
                      ("3. It is done", "It says so for 5 seconds", bar(whole("claude", .done(seconds: 25)).view, corner()), []),
                      ("4. Back to rest", "To the two, or to the one you had chosen", rest, [])])
    _ = w
}
do {
    let c = corner(), g = corner(3), lit = corner(3), about = corner(3), m = MenuView(), a = MenuView()
    a.show(about: true)
    steps("settings", [("1. Hold the corner for a second", "The call button and the gear take the place of the time", bar(pair(), c), [c]),
                       ("2. Tap the gear", "It stays lit while the settings are open", bar(pair(), g), [g.mainButton]),
                       ("3. Tap what you want to change", "Hold Quit for a second to quit. Tap the gear again to close", bar(pair(), lit, menu: m), [lit.mainButton]),
                       ("4. About", "Version, updates and links. Slide for the rest, and tap the arrow to go back", bar(pair(), about, menu: a), [])])
}
list("pace", width: 318, [(window(42), "On pace", "The bar is behind the marker"), (window(72), "Too fast", "The bar went past the marker"), (window(91), "Above 80%", "The number and the bar turn red")])
func context(_ used: Int) -> NSView { let v = ContextView(); v.update(ContextUse(session: "s", used: used, limit: 400_000)); return v }
func seven() -> NSView { let v = WindowView(); v.update(win("7d", 18, 5040), stale: false, now: Date()); return v }
list("context", width: 318, [(seven(), "Weekly use", "How much of the 7-day limit is gone"), (context(245_000), "Context", "How full the last conversation is"), (context(352_000), "Above 80%", "Close to being compacted")])
list("corner", width: 346, right: true, [(corner(0), "1. Temperature and time", "Tap or swipe for the next one"), (corner(1), "2. Date and time", "In your Mac's format"), (corner(2), "3. Today's forecast", "Now, high, low, chance of rain")])
list("call", width: 346, right: true, [(corner(3), "1. Hold the corner for a second", "Then tap the button with the five bars"), (corner(0, call: CallState()), "2. On the call", "Turn the microphone off or on, or hang up"), (corner(0, call: CallState(muted: true)), "3. Muted", "Only the call, not your Mac")])
list("assistants", width: 560, k: 1.5, [(row([ProviderIcon("claude"), meter("claude", .working(word: "Thinking", seconds: 12))], 10), "Claude", "orange"), (row([ProviderIcon("codex"), meter("codex", .working(word: "Running", seconds: 12))], 10), "ChatGPT (Codex)", "green")])
do {
    let mono = meter()
    UserDefaults.standard.set(true, forKey: sansFontKey)
    let sans = meter()
    UserDefaults.standard.removeObject(forKey: sansFontKey)
    list("fonts", width: 560, k: 1.6, [(mono, "SF Mono", "the default"), (sans, "SF Sans", "a little softer")])
}
do {
    let w = whole(), v = live(w.view), k: CGFloat = 1.95
    page("anatomy", 280) {
        let t = NSRect(x: 24, y: 104, width: 792, height: 70), x = t.minX + 30
        tile(t)
        place(v, x: x, midY: t.midY, k)
        let five = w.meter.subviews.compactMap { $0 as? WindowView }.first!, week = w.meter.subviews.compactMap { $0 as? FadeSlot }.first!
        let at = { (p: NSView) in spot(p, in: v, x: x, midY: t.midY, k).insetBy(dx: p is NSTextField ? 2 * k : 0, dy: 0) }   // a text field has 2 points of its own at each side
        func mark(_ r: NSRect, above: Bool, _ title: String, _ lines: [String]) {
            let y = above ? t.minY - 5 : t.maxY + 5
            blue.setFill(); NSRect(x: r.minX, y: y - 0.75, width: r.width, height: 1.5).fill()
            line(r.midX, y, above ? y - 16 : y + 16)
            caption(title, lines, r.midX, above ? y - 40 - CGFloat(lines.count) * 18 : y + 22, .center)
        }
        let bar = at(five.bar), tick = bar.minX + bar.width * five.bar.marker!
        mark(at(five.percent), above: true, "Used so far", [])
        mark(NSRect(x: tick - 4, y: 0, width: 8, height: 1), above: true, "Time marker", ["the clock in", "this window"])
        mark(at(week), above: true, "Weekly window", ["the same reading for 7 days,", "or context: tap to change"])
        mark(at(w.back), above: false, "Back", ["to the two", "assistants"])
        mark(at(five.bar), above: false, "Bar", ["fills up as", "you use it"])
        mark(at(five.reset), above: false, "Resets in", [])
    }
}
do {
    let c = corner(), w = whole(), v = live(bar(w.view, c)), k: CGFloat = 0.86
    page("gestures", 260) {
        let t = NSRect(x: 17, y: 108, width: 806, height: 40), x: CGFloat = 84
        tile(t)
        place(v, x: x, midY: t.midY, k)
        NSColor(white: 0.7, alpha: 1).setFill(); NSBezierPath(ovalIn: NSRect(x: 48, y: t.midY - 9, width: 18, height: 18)).fill()
        symbol("xmark", 8, .black, 57, t.midY)
        // The Control Strip, which belongs to macOS.
        let strip = NSRect(x: 630, y: t.midY - 13, width: 186, height: 26)
        NSColor(white: 0.2, alpha: 1).setFill(); NSBezierPath(roundedRect: strip, xRadius: 5, yRadius: 5).fill()
        symbol("chevron.left", 11, .white, strip.minX + 8, t.midY)
        for (i, n) in ["camera.fill", "magnifyingglass", "speaker.wave.2.fill", "sun.max.fill"].enumerated() {
            NSColor(white: 0.13, alpha: 1).setFill(); NSRect(x: strip.minX + 16 + CGFloat(i) * 42.5, y: strip.minY, width: 1, height: 26).fill()
            symbol(n, 12, .white, strip.minX + 37.5 + CGFloat(i) * 42.5, t.midY)
        }
        let five = w.meter.subviews.compactMap { $0 as? WindowView }.first!, week = w.meter.subviews.compactMap { $0 as? FadeSlot }.first!
        func touch(_ r: NSRect, above: Bool, _ title: String, _ lines: [String]) {
            let b = box(r, in: t, pad: 3.5, margin: 4)
            line(b.midX, above ? b.minY : b.maxY, above ? t.minY - 15 : t.maxY + 15)
            caption(title, lines, b.midX, above ? t.minY - 40 - CGFloat(lines.count) * 18 : t.maxY + 20, .center)
        }
        let at = { spot($0, in: v, x: x, midY: t.midY, k) }
        touch(NSRect(x: 48, y: 0, width: 18, height: 1), above: false, "Close", ["the bar icon", "brings it back"])
        touch(at(w.back), above: true, "Back", ["tap: the two", "side by side"])
        touch(at(five), above: false, "Meter", ["tap: open the app", "hold: refresh now"])
        touch(at(week), above: true, "Weekly use or context", ["tap or swipe to switch"])
        touch(at(c), above: false, "Corner", ["tap or swipe: time, date, forecast", "hold for 1 second: call button and settings"])
    }
}

page("tray", 150) {
    // The Control Strip with the app's icon.
    let strip = NSRect(x: 24, y: 24, width: 610, height: 64), first: CGFloat = 34, key: CGFloat = 115.2
    tile(strip.insetBy(dx: -4, dy: -4))
    NSColor(white: 0.2, alpha: 1).setFill(); NSBezierPath(roundedRect: strip, xRadius: 9, yRadius: 9).fill()
    symbol("chevron.left", 24, .white, strip.minX + first / 2, strip.midY)
    for i in 0..<5 { NSColor(white: 0.13, alpha: 1).setFill(); NSRect(x: strip.minX + first + CGFloat(i) * key, y: strip.minY, width: 2, height: strip.height).fill() }
    let mid = { (i: Int) in strip.minX + first + 1 + (CGFloat(i) + 0.5) * key }
    draw(trayIcon, mid(0), strip.midY, 2)
    for (i, n) in ["camera.fill", "magnifyingglass", "speaker.wave.2.fill", "sun.max.fill"].enumerated() { symbol(n, 28, .white, mid(i + 1), strip.midY) }
    let b = box(NSRect(x: mid(0) - 32, y: 0, width: 64, height: 1), in: strip, pad: 16, margin: 6)
    line(b.midX, strip.maxY + 2, strip.maxY + 22)
    caption("Bring the bar back", [], b.midX, strip.maxY + 27, .center)
}

stage.contentView!.layoutSubtreeIfNeeded()
RunLoop.main.run(until: Date().addingTimeInterval(1.5))
corners.forEach { $0.update(weather); $0.tick(now: clock) }
RunLoop.main.run(until: Date().addingTimeInterval(0.3))
stage.contentView!.layoutSubtreeIfNeeded()
for (name, height, paint) in pages {
    let p = Page(height: height, paint)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1680, pixelsHigh: Int(height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = p.bounds.size
    p.cacheDisplay(in: p.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
}
keys.forEach(UserDefaults.standard.removeObject)
print("\(pages.count) pictures")
