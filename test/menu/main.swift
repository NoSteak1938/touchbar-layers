// Run: swiftc $(ls app/Sources/*.swift | grep -v main.swift) test/menu/main.swift -o /tmp/t && /tmp/t [folder for pictures]
import AppKit
// As TapView in main.swift: 4 points at each side.
final class TapView2: NSView {
    init(_ v: NSView) {
        super.init(frame: .zero)
        v.translatesAutoresizingMaskIntoConstraints = false
        addSubview(v)
        NSLayoutConstraint.activate([v.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4), v.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
                                     v.centerYAnchor.constraint(equalTo: centerYAnchor), heightAnchor.constraint(equalToConstant: 30)])
    }
    required init?(coder: NSCoder) { fatalError() }
}
func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL: \(what)"); exit(1) } }
_ = NSApplication.shared
let keys = [sansFontKey, "fahrenheit", "clock24", "autostart"]
keys.forEach(UserDefaults.standard.removeObject)
Prefs.fahrenheit = false; Prefs.clock24 = true
func picture(_ v: NSView, _ name: String) {
    guard CommandLine.arguments.count > 1 else { return }
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width * 2), pixelsHigh: 60, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = v.bounds.size
    v.cacheDisplay(in: v.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/\(name).png"))
}
MenuView.version = "0.3.0"; MenuView.name = "Touch Bar AI Sidekick"; MenuView.stage = "beta"; let m = MenuView()
var quits = 0
m.onQuit = { quits += 1 }
func press(_ text: String) { let v = m.items.first { "\($0.name) \($0.value)".contains(text) }; check(v?.accessibilityPerformPress() == true, "press \(text)") }
func fits(_ what: String) {
    check(m.gap >= 24, "\(what): room between items, \(m.gap)")
    for (a, b) in zip(m.items, m.items.dropFirst()) { check(abs(a.frame.maxX - b.frame.minX) < 0.01, "\(what): no gap between touch areas") }
    check(m.items.allSatisfy { $0.frame.width >= 44 }, "\(what): touch areas")
}
fits("settings"); check(!m.changed, "nothing changed yet"); check(!m.more.left && !m.more.right, "settings fit without sliding"); picture(m, "1-settings")
let about = m.items[4].frame
press("Autostart"); check(!Prefs.autostart && m.items[4].frame == about, "autostart off, nothing moves")
press("Temp"); check(Prefs.fahrenheit, "°F"); press("Time"); check(!Prefs.clock24, "12h"); press("Font"); check(Prefs.sans && m.changed, "Sans")
fits("settings in Sans"); picture(m, "2-changed")
press("Font"); m.items[5].show(fill: 0.6); picture(m, "3-quit")
press("Quit"); check(quits == 1, "quit")
press("About"); check(m.inAbout, "about"); fits("about"); check(!m.more.left && m.more.right, "more to the right"); picture(m, "4-about")
m.slide(to: m.items.last!.frame.maxX - MenuView.width); check(m.more.left && !m.more.right, "the end"); picture(m, "4-about-end")
m.slide(to: 0)
let credits = m.items[6].frame
for (i, u) in MenuView.Update.allCases.enumerated() { m.show(update: u); fits("\(u)"); check(m.items[6].frame == credits, "\(u): nothing moves"); picture(m, "5-update-\(i)") }
m.show(update: .ask); check(m.items.contains { $0.value == "How to use" }, "guide")
let tag = { (s: String) in MenuView.read(status: 200, Data("{\"tag_name\":\"\(s)\"}".utf8), current: "0.3.0") }
check(tag("v0.10.0") == (.new, "0.10.0") && tag("v0.3.0").0 == .latest && tag("v0.2.9").0 == .latest, "versions")
check(MenuView.read(status: 404, nil, current: "0.3.0").0 == .latest, "nothing published")
check(MenuView.read(status: nil, nil, current: "0.3.0").0 == .offline && MenuView.read(status: 200, Data("x".utf8), current: "0.3.0").0 == .offline, "no answer")
press("‹"); check(!m.inAbout && !m.more.right, "back to settings")
// The corner: call and gear at rest, microphone and end during a call.
var pressed: [CallPress] = []
let c = MiniStatusView(press: { pressed.append($0) })
c.show(page: 3)
_ = c.micButton.accessibilityPerformPress(); _ = c.mainButton.accessibilityPerformPress()
c.update(call: CallState())
_ = c.micButton.accessibilityPerformPress(); _ = c.mainButton.accessibilityPerformPress()
check(pressed == [.dial, .menu, .mic, .end], "corner \(pressed)")
c.update(call: nil)
c.frame = NSRect(x: 0, y: 0, width: 120, height: 30); c.layoutSubtreeIfNeeded()
check(c.hitTest(NSPoint(x: 90, y: 15)) === c, "the touch stays with the corner")
c.frame = NSRect(origin: .zero, size: c.fittingSize); c.layoutSubtreeIfNeeded(); picture(c, "0-corner")
// On the bar: the menu covers the limits and the call button, and the gear is the same one, in the same place.
let d = MiniStatusView(press: { _ in }); d.show(page: 3)
let bar = MainView(left: NSTextField(labelWithString: "5h 42%"), right: TapView2(d))
bar.layoutSubtreeIfNeeded()
let gear = { d.mainButton.convert(d.mainButton.bounds, to: bar) }
let was = gear()
check(was.minX == MainView.gear && was.width == 56, "gear at \(was)")
m.slide(to: 0); d.menuOpen = true; check(d.mainButton.lit.alphaValue == 1 && d.mainButton.lit.frame.size == was.size, "the gear lights up"); bar.cover(with: m); bar.layoutSubtreeIfNeeded()
check(gear() == was, "the gear does not move")
check(bar.hitTest(NSPoint(x: 590, y: 15)) === d, "the gear can be touched"); check(bar.hitTest(NSPoint(x: 520, y: 15))?.isDescendant(of: m) == true, "the menu covers the call button")
picture(bar, "6-bar")
d.menuOpen = false; check(d.mainButton.lit.alphaValue == 0, "and goes back")
bar.left = NSTextField(labelWithString: "new"); check(bar.subviews.count == 3, "the limits are replaced")
keys.forEach(UserDefaults.standard.removeObject)
print("ok")
