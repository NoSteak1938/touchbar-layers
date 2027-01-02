// Run: swiftc $(ls app/Sources/*.swift | grep -v main.swift) test/pair/main.swift -o /tmp/t && /tmp/t [folder for pictures]
import AppKit
func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL: \(what)"); exit(1) } }
_ = NSApplication.shared

let show = { (asking: String?, call: Bool, busy: String?, byHand: Bool, pair: Bool, chosen: String?) in
    Provider.shown(asking: asking, call: call, busy: busy, byHand: byHand, pair: pair, chosen: chosen, resting: "claude") }
check(show(nil, false, nil, false, true, nil) == nil, "both at rest")
check(show(nil, false, nil, false, true, "codex") == "codex", "the chosen one at rest")
check(show(nil, false, nil, false, false, "codex") == "claude" && show(nil, false, nil, true, false, nil) == "claude", "only one open: no pair, whatever was chosen")
check(show(nil, false, "codex", false, true, nil) == "codex" && show(nil, false, "codex", false, true, "claude") == "codex", "the one working")
check(show(nil, false, "codex", true, true, nil) == nil && show(nil, false, "codex", true, true, "claude") == "claude", "a tap during a task is kept")
check(show("codex", false, "claude", true, true, nil) == "codex" && show(nil, true, "codex", true, true, nil) == "claude", "a request and a call come first")

let at = { (m: Double) in QuotaLogic.iso.string(from: Date().addingTimeInterval(m * 60 - 30)) }
func provider(_ used: Double, _ left: Double, error: String? = nil, empty: Bool = false) -> QuotaProvider {
    QuotaProvider(windows: empty ? [] : [QuotaWindow(id: "5h", label: "5h", minutes: 300, remainingPercent: 100 - used, resetsAt: at(left)), QuotaWindow(id: "7d", label: "7d", minutes: 10080, remainingPercent: 50, resetsAt: at(5000))], fetchedAt: at(0), error: error)
}
let two = QuotaCache(providers: ["claude": provider(42, 119), "codex": provider(12, 250)])
check(PairView.ready(two), "both have limits")
check(!PairView.ready(nil) && !PairView.ready(QuotaCache(providers: ["claude": provider(1, 1)])), "one without data")
check(!PairView.ready(QuotaCache(providers: ["claude": provider(1, 1, error: "not_signed_in"), "codex": provider(1, 1)])) && !PairView.ready(QuotaCache(providers: ["claude": provider(1, 1), "codex": provider(1, 1, empty: true)])), "signed out, or no limits")
check(PairView.ready(QuotaCache(providers: ["claude": provider(1, 1, error: "no_answer"), "codex": provider(1, 1)])), "a failed poll keeps the last numbers")

var tapped: [String] = []
let v = PairView { tapped.append($0) }
v.update(two)
for sans in [true, false] {
    UserDefaults.standard.set(sans, forKey: sansFontKey)
    let wide = PairView { _ in }; wide.update(QuotaCache(providers: ["claude": provider(100, 299), "codex": provider(100, 299)]))
    check(wide.fittingSize.width < MainView.width - 158 - 8, "room for the corner's widest page, \(wide.fittingSize.width)")
}
UserDefaults.standard.removeObject(forKey: sansFontKey)
v.halves[0].tap(NSClickGestureRecognizer()); v.halves[1].tap(NSClickGestureRecognizer())
check(tapped == ["claude", "codex"], "each half shows its own")
v.frame.size = v.fittingSize; v.layoutSubtreeIfNeeded()
check(v.halves.allSatisfy { $0.frame.width > 100 && $0.frame.height == 30 }, "touch areas")
if CommandLine.arguments.count > 1 {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width * 2), pixelsHigh: 60, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = v.bounds.size
    v.cacheDisplay(in: v.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/pair.png"))
}
print("ok")
