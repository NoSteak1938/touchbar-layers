// Touch Bar AI Sidekick: draws the limits, the activity and the settings over the system Touch Bar.

import AppKit

final class App: NSObject, NSApplicationDelegate, NSTouchBarDelegate, NSMenuDelegate {
    static let trayId = "com.touchbarlayers.tray"
    let approvals = Approvals()
    let calls = Calls()
    // During the demo only its own made-up call shows.
    private var call: CallState? { demo.map(\.call) ?? calls.state }
    var activities = Dictionary(uniqueKeysWithValues: Provider.all.map { ($0, Activity()) })
    var slot: FadeSlot?
    private var slotViews: [String: NSView] = [:]
    private var approvalKey: String?
    private var approvalViews: [ObjectIdentifier: NSView] = [:]   // one for each meter: a view has a single place
    private var callViews: [ObjectIdentifier: CallView] = [:]
    // The one shown at rest; the meter moves to the other one while that is the one in use.
    private let usual = "claude"
    private var shownSlot = ""
    private var shownProvider = ""
    // shortcut: with both assistants working, the one with the latest event is shown; upgrade when the bar can hold two.
    private var busy: String? { Provider.all.filter { activities[$0]!.state() != .idle }.max { activities[$0]!.lastEvent < activities[$1]!.lastEvent } }
    private var shown: String? {
        Provider.shown(asking: approvals.provider, call: call != nil, busy: busy, byHand: byHand, pair: pairReady, chosen: chosen,
                       resting: Provider.isOpen(usual) ? usual : Provider.all.first { meterReady($0) } ?? usual)
    }
    var provider: String { shown ?? usual }
    // The last choice at rest: one assistant, or nil for the two side by side.
    private var chosen: String? {
        get { UserDefaults.standard.string(forKey: "shownAssistant") }
        set { UserDefaults.standard.set(newValue, forKey: "shownAssistant") }
    }
    private var byHand = false   // tapped during a task: it is kept until the task is over
    private var pairReady: Bool { demo == nil && Provider.all.allSatisfy { Provider.isOpen($0) } && PairView.ready(quotaCache()) }
    private func choose(_ p: String?) {
        log("shown: \(p ?? "both")")
        // After the touch is over: the tap takes this view off the bar.
        DispatchQueue.main.async { self.chosen = p; self.byHand = true; self.renderActivity() }
    }
    // An open app is enough for the usual assistant; the other one also needs limits to show.
    private func meterReady(_ p: String) -> Bool {
        Provider.isOpen(p) && (p == usual || quotaCache()?.providers?[p]?.windows?.isEmpty == false)
    }
    var assistantOpen: Bool { demo.map { !$0.closed } ?? Provider.all.contains { meterReady($0) } }
    // The icon tells the assistants apart, so it shows only while both are in use.
    private var bothOpen: Bool {
        demo?.both ?? Provider.all.allSatisfy { Provider.isOpen($0) || activities[$0]!.state() != .idle || approvals.provider == $0 }
    }

    private static func apply(_ msg: [String: String], to list: inout [String: Activity]) {
        let p = msg["provider"] ?? "claude"
        guard let session = msg["session"], list[p] != nil else { return }
        list[p]?.handle(event: msg["event"] ?? "", session: session, tool: msg["tool"] ?? "",
                        subagent: msg["subagent"] == "1", error: msg["error"] ?? "")
        if let used = msg["used"].flatMap(Int.init), let limit = msg["limit"].flatMap(Int.init) {
            list[p]?.setContext(session: session, used: used, limit: limit)
        }
    }

    // MARK: demo (scripts/demo.mjs): made-up data over the real one, which comes back at the end

    private struct Demo {
        var activities: [String: Activity]
        var last = Date()
        var closed = false, both = false, font = false
        var call: CallState?
        // Percent used, minutes left and tokens; "tween" moves them little by little.
        var values = ["claude.5h": 42.0, "claude.7d": 18, "claude.5hLeft": 119, "claude.7dLeft": 5070, "claude.context": 0,
                      "codex.5h": 42.0, "codex.7d": 18, "codex.5hLeft": 119, "codex.7dLeft": 5070]
        var tweens: [String: (from: Double, to: Double, start: Date, time: Double)] = [:]
    }
    private var demo: Demo?
    private var demoTimer: Timer?

    private func demoStep(_ step: String, _ msg: [String: String]) {
        if step == "end" { endDemo(); return }
        if demo == nil {
            demo = Demo(activities: activities)
            for p in Provider.all { activities[p]!.reset() }
            QuotaView.demoPage = .week
            QuotaLogic.steady = true
            QuotaView.forgetNotices()
        }
        demo!.last = Date()
        demo!.closed = step == "closed"
        switch step {
        case "both":
            demo!.both = true
            // In one step, so that the icon first comes in with ChatGPT and not on Claude's meter.
            if msg["provider"] == "codex" { activities["codex"]!.handle(event: "UserPromptSubmit", session: "demo", tool: "") }
        case "one": demo!.both = false
        case "alarm": demo!.values["claude.5h"] = 92
        case "calm": demo!.values["claude.5h"] = 42; demo!.values["claude.7d"] = 18
        case "weekalarm": demo!.values["claude.7d"] = 91
        case "call": demo!.call = CallState()
        case "dial": corner.map { showPress($0.micButton) }; demo!.call = CallState(connecting: true)
        case "calllocked": demo!.call = CallState(locked: true)
        case "mute", "unmute", "hangup":
            corner.map { showPress(step == "hangup" ? $0.mainButton : $0.micButton) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                self.demo?.call = step == "hangup" ? nil : CallState(muted: step == "mute")
                self.renderActivity()
            }
        case "press": approvals.pressDemo(in: Array(approvalViews.values))
        case "speed": for p in Provider.all { activities[p]!.speed = Double(msg["over"] ?? "") ?? 1 }
        case "tween":
            let time = Double(msg["over"] ?? "") ?? 0
            for (k, v) in demo!.values { if let to = msg[k].flatMap(Double.init) { demo!.tweens[k] = (v, to, Date(), time) } }
            if demoTimer == nil {
                demoTimer = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] _ in self?.demoFrame() }
            }
        case "week", "context": QuotaView.demoPage = QuotaView.Page(rawValue: step)
        case "font": demo!.font.toggle(); toggleFont()
        case "page0", "page1", "page2", "page3": corner?.show(page: Int(step.suffix(1)))
        case "pt", "es", "en": demoLanguage = step
        default: break
        }
        drawQuota()
    }

    // Leaves and arrives slowly, with no jolt in between.
    private static func ease(_ x: Double) -> Double { x * x * x * (x * (6 * x - 15) + 10) }

    private func demoFrame() {
        guard demo != nil else { return }
        for (k, t) in demo!.tweens {
            let x = t.time > 0 ? min(1, Date().timeIntervalSince(t.start) / t.time) : 1
            demo!.values[k] = t.from + (t.to - t.from) * App.ease(x)
            if x >= 1 { demo!.tweens[k] = nil }
        }
        if demo!.tweens.isEmpty { demoTimer?.invalidate(); demoTimer = nil }
        if let used = demo!.values["claude.context"], used > 0 { activities["claude"]!.setContext(session: "demo", used: Int(used), limit: 400_000) }
        drawQuota()
    }

    private func endDemo() {
        guard let d = demo else { return }
        demo = nil
        demoTimer?.invalidate()
        demoTimer = nil
        demoLanguage = nil
        QuotaView.demoPage = nil
        QuotaLogic.steady = false
        QuotaView.forgetNotices()
        activities = d.activities
        corner?.show(page: nil)
        if d.font { toggleFont() }
        drawQuota()
    }

    private func quotaCache() -> QuotaCache? {
        guard let demo else {
            guard Provider.simulated else { return QuotaLogic.load() }
            let at = { (minutes: Double) in QuotaLogic.iso.string(from: Date().addingTimeInterval(minutes * 60 - 30)) }
            var all = QuotaLogic.load()?.providers ?? [:]
            all["codex"] = QuotaProvider(windows: [QuotaWindow(id: "5h", label: "5h", minutes: 300, remainingPercent: 88, resetsAt: at(250)),
                                                   QuotaWindow(id: "7d", label: "7d", minutes: 10080, remainingPercent: 69, resetsAt: at(7860))], fetchedAt: at(0), error: nil)
            return QuotaCache(providers: all)
        }
        let at = { (s: TimeInterval) in QuotaLogic.iso.string(from: Date().addingTimeInterval(s)) }
        let v = { (k: String) in demo.values[k] ?? 0 }
        return QuotaCache(providers: Dictionary(uniqueKeysWithValues: Provider.all.map { p in
            let windows = [("5h", 300.0), ("7d", 10080.0)].map { id, minutes in
                QuotaWindow(id: id, label: id, minutes: minutes, remainingPercent: 100 - v("\(p).\(id)"), resetsAt: at(v("\(p).\(id)Left").rounded() * 60 - 30))
            }
            return (p, QuotaProvider(windows: windows, fetchedAt: at(0), error: nil))
        }))
    }
    let placement = Int(ProcessInfo.processInfo.environment["TBL_PLACEMENT"] ?? "") ?? 0

    var bar: NSTouchBar?
    var trayItem: NSCustomTouchBarItem?
    var statusItem: NSStatusItem?
    private var cityItem: NSMenuItem?
    private var cityWindow: CityWindow?
    var quotaViews: [QuotaView] = []
    private var pairView: PairView?
    private var taps: [TapView] = []   // of the meter's place
    private var corner: MiniStatusView?
    var fastTick: Timer?
    var location: LocationTracker?
    var quotaWatch: DispatchSourceFileSystemObject?
    var tick: Timer?
    private var beat: Timer?
    private var menu: MenuView?
    private var main: MainView?
    private var turning = false   // the menu is coming in or going away
    // Started by scripts/prototype.sh in place of the installed app, which comes back after it.
    private let prototype = ProcessInfo.processInfo.environment["TBL_PROTOTYPE"] != nil
    private var marked = Date.distantPast
    private var cacheChanged = false

    func applicationDidFinishLaunching(_ n: Notification) {
        guard PrivateTB.available else { log("private Touch Bar API not available"); NSApp.terminate(nil); return }
        setupStatusItem()
        setupTray()
        approvals.onChange = { [weak self] in self?.renderActivity() }
        approvals.onEvent = { [weak self] msg in
            guard let self else { return }
            self.markActivity(msg)
            if msg["event"] == "Demo" { self.demoStep(msg["tool"] ?? "", msg) }
            // During the demo the real events are kept aside.
            else if self.demo != nil, msg["session"]?.hasPrefix("demo") != true { App.apply(msg, to: &self.demo!.activities) }
            else { self.demo?.last = Date(); App.apply(msg, to: &self.activities) }
            self.renderActivity()
        }
        approvals.start()
        calls.onChange = { [weak self] in self?.renderActivity() }
        calls.canDial = { [weak self] in self?.corner?.canDial == true }
        calls.start()

        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let self, let id = app?.bundleIdentifier, let p = Provider.all.first(where: { Provider.appIds($0).contains(id) }) else { return }
                // A moment later, so the list of running apps is up to date.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    Provider.refreshOpen()
                    if !Provider.isOpen(p) { self.activities[p]?.reset() }
                    // The collector rests while both apps are closed.
                    else if name == NSWorkspace.didLaunchApplicationNotification { refreshQuota() }
                    self.renderActivity()
                }
            }
        }
        ws.addObserver(self, selector: #selector(reapply), name: NSWorkspace.didWakeNotification, object: nil)
        // After sleep, ask for fresh data right away, before the old data turns gray.
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.location?.refresh()
            refreshQuota()
        }
        ws.addObserver(self, selector: #selector(reapply), name: NSWorkspace.screensDidWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(reapply), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)

        watchQuota()
        // Every 30 s, recalculate the time to reset and staleness (no redraw if nothing changed).
        tick = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in Provider.refreshOpen(); self?.drawQuota(); self?.corner?.update(MonitorData.load()) }
        tick?.tolerance = 3
        // The prototype uses the place the installed app found, so macOS does not ask again.
        if !prototype {
            location = LocationTracker()
            location?.onDenied = { [weak self] in if Place.read() == nil, !UserDefaults.standard.bool(forKey: App.citySkipped) { self?.chooseCity() } }
            location?.start()
        }

        // The installer turns it on again to start the app.
        if !prototype, !Prefs.autostart { App.setAutostart(false) }
        apply()
        log("started")
    }

    @objc func reapply() {
        log("reapply")
        apply()
    }

    // MARK: rendering

    func apply() {
        if let old = bar { PrivateTB.dismiss(old); bar = nil }
        menu = nil; main = nil; slot = nil; corner = nil; turning = false
        forgetViews()
        scheduleLocal()
        setSystemMode("appWithControlStrip")
        let b = NSTouchBar()
        b.delegate = self
        b.defaultItemIdentifiers = [mainId]
        bar = b
        PrivateTB.setControlStripPresence(App.trayId, true)
        PrivateTB.present(b, placement: placement, trayId: App.trayId)
    }

    private func forgetViews() {
        quotaViews = []; pairView = nil; taps = []; slotViews = [:]; shownSlot = ""; approvalKey = nil; approvalViews = [:]; callViews = [:]
    }

    private let mainId = NSTouchBarItem.Identifier("tbl.main")

    // The limits and the corner, in one piece, so that the menu opens over them and the gear never leaves.
    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier id: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        let corner = MiniStatusView { [weak self] in
            guard let self, self.demo == nil else { return }
            if $0 != .menu { self.calls.press($0) } else if self.menu == nil { self.openMenu() } else { self.closeMenu() }
        }
        corner.update(call: call)
        self.corner = corner
        let v = MainView(left: makeSlot(), right: TapView(content: corner))
        main = v
        let item = NSCustomTouchBarItem(identifier: id)
        item.view = v
        return item
    }

    // One place for the meter, the approve buttons and the ones that open an assistant.
    private func makeSlot() -> FadeSlot {
        let s = FadeSlot(slotView())
        slot = s
        DispatchQueue.main.async { [weak self] in self?.renderActivity() }
        return s
    }

    // MARK: the meter's place

    private func slotView() -> NSView {
        // With the app open the buttons take the 7d place inside the meter; closed, they take the place of the open buttons.
        let p = provider
        let mode = slotMode(p)
        if mode != "approve", let v = slotViews[mode] { return v }
        let v: NSView
        switch mode {
        case "approve": v = approvals.makeView()
        case "open": v = openButtons()
        case "pair":
            let pv = PairView { [weak self] in self?.choose($0) }
            pv.update(quotaCache())
            pairView = pv
            taps += pv.halves
            v = pv
        default:
            let qv = QuotaView(provider: p)
            qv.update(quotaCache())
            quotaViews.append(qv)
            let back = pairReady
            let row = NSStackView(views: bothOpen && !back ? [ProviderIcon(p), qv] : [qv])
            row.spacing = 10
            let tap = TapView(content: row, onTap: { App.openApp(p) }, onLong: refreshQuota)
            tap.takesTap = { [weak qv] in qv?.turn(at: $0) ?? false }
            taps.append(tap)
            if back {
                let both = NSStackView(views: [NSImageView(image: backArrow), ProviderIcon(p)])
                both.spacing = 7
                both.edgeInsets.right = 6   // more room for the finger
                let button = TapView(content: both, onTap: { [weak self] in self?.choose(nil) })
                taps.append(button)
                let all = NSStackView(views: [button, tap])
                all.spacing = 0   // 4 inside each one
                v = all
            } else { v = tap }
        }
        slotViews[mode] = v
        return v
    }

    private func slotMode(_ p: String) -> String { assistantOpen ? shown == nil ? "pair" : "meter-\(p)\(pairReady ? "-back" : bothOpen ? "-icon" : "")" : approvals.waiting ? "approve" : "open" }

    // SF Mono <-> SF Sans, fading the bar out and back in.
    func toggleFont() {
        UserDefaults.standard.set(!UserDefaults.standard.bool(forKey: sansFontKey), forKey: sansFontKey)
        log("font: \(UserDefaults.standard.bool(forKey: sansFontKey) ? "SF Sans" : "SF Mono")")
        fade([main].compactMap { $0 }, to: 0, 0.2) {
            self.apply()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                guard let main = self.main else { return }
                main.wantsLayer = true
                main.alphaValue = 0
                self.fade([main], to: 1, 0.2)
            }
        }
    }

    private func fade(_ views: [NSView], to alpha: CGFloat, _ time: TimeInterval, then done: @escaping () -> Void = {}) {
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = time
            views.forEach { $0.animator().alphaValue = alpha }
        }, completionHandler: done)
    }

    // MARK: the settings, over the limits. The gear stays where it is and only changes color.

    private func openMenu() {
        guard menu == nil, !turning, let main, let slot, let corner, !approvals.waiting, call == nil else { return }
        let m = MenuView()
        m.onQuit = { [weak self] in self?.quit() }
        if !prototype { m.onAutostart = { App.setAutostart($0) } }
        m.alphaValue = 0
        menu = m
        turning = true
        corner.menuOpen = true
        fade([slot, corner.micButton], to: 0, 0.1) { [weak self] in
            guard let self, self.menu === m else { return }   // the bar was drawn again meanwhile
            self.turning = false
            slot.isHidden = true
            main.cover(with: m)
            self.fade([m], to: 1, 0.1)
            log("menu: open")
            self.renderActivity()
        }
    }

    private func closeMenu() {
        guard let m = menu, !turning, let main, let corner else { return }
        turning = true
        corner.menuOpen = false
        fade([m], to: 0, 0.1) { [weak self] in
            guard let self, self.menu === m else { return }
            self.turning = false
            self.menu = nil
            m.removeFromSuperview()
            if m.changed {
                self.forgetViews()
                main.left = self.makeSlot()
                self.slot?.alphaValue = 0
                corner.restyle()
            }
            guard let slot = self.slot else { return }
            slot.isHidden = false
            self.fade([slot, corner.micButton], to: 1, 0.1)
            log("menu: closed")
            self.renderActivity()
        }
    }

    // launchd opens the app at login, unless it is told not to. The one running now goes on.
    private static func setAutostart(_ on: Bool) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = [on ? "enable" : "disable", "gui/\(getuid())/com.touchbarlayers.app"]
        do { try p.run() } catch { log("autostart: \(error.localizedDescription)") }
    }

    func renderActivity() {
        // The demo script stopped halfway.
        if let d = demo, Date().timeIntervalSince(d.last) > 20 { endDemo(); return }   // draws again by itself
        if approvals.key != approvalKey {
            approvalKey = approvals.key
            approvalViews = [:]
        }
        if call == nil { callViews = [:] }
        if busy == nil { byHand = false }
        // A request or a call needs its buttons.
        if approvals.waiting || call != nil || demo != nil { closeMenu() }
        corner?.update(call: call)
        let now = "\(slotMode(provider)) \(approvalKey ?? "")"
        let target = slot != nil && now != shownSlot ? slotView() : nil
        // A tap meant for ✓ or ✕ must not also be taken by the meter's own tap.
        taps.flatMap(\.gestureRecognizers).forEach { $0.isEnabled = !approvals.waiting }
        for v in quotaViews {
            guard let a = activities[v.provider] else { continue }
            // The one on its way out keeps still.
            if let slot, v.isDescendant(of: slot), target.map({ !v.isDescendant(of: $0) }) ?? (slot.leaving.map { v.isDescendant(of: $0) } ?? false) { continue }
            var buttons: NSView?
            if approvals.provider == v.provider {
                buttons = approvalViews[ObjectIdentifier(v)] ?? approvals.makeView()
                approvalViews[ObjectIdentifier(v)] = buttons
            }
            let call = v.provider == "claude" ? self.call : nil
            if let call, buttons == nil {
                let c = callViews[ObjectIdentifier(v)] ?? CallView(accent: Provider.accent(v.provider))
                c.update(call)
                callViews[ObjectIdentifier(v)] = c
                buttons = c
            }
            v.show(a.state(), approval: buttons, call: call, context: a.context, tasks: a.tasks())
        }
        // Last, so the new view comes in complete. Another assistant wipes in; anything else fades.
        if let target {
            slot?.show(target, wipe: assistantOpen && shownSlot.hasPrefix("meter-") && shown != nil && shownProvider != provider)
            shownSlot = now
            shownProvider = provider
        }
        keepBeat()
    }

    // Counts the seconds and takes "Done" and the notices away. At rest nothing moves, so there is no timer: events draw.
    private func keepBeat() {
        let moving = demo != nil || slot != nil && (QuotaView.noticeShown || activities.values.contains {
            switch $0.state() { case .working, .done: return true; default: return false }
        })
        if !moving { beat?.invalidate(); beat = nil; return }
        guard beat == nil else { return }
        beat = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.renderActivity() }
        beat?.tolerance = 0.05
    }

    // MARK: limits data

    // Stand in for the usage meter while both apps are closed: one icon each, in a gray squircle outline.
    private func openButtons() -> NSView {
        let stack = NSStackView(views: Provider.all.map { p in
            let b = squircleButton(squircleImage { ProviderIcon.draw(p, in: $0) }, label: L("Open") + " " + Provider.name(p), target: self, action: #selector(openAssistant(_:)))
            b.identifier = NSUserInterfaceItemIdentifier(p)
            return b
        })
        stack.spacing = 8
        return stack
    }

    @objc private func openAssistant(_ sender: NSButton) { if let p = sender.identifier?.rawValue { App.openApp(p) } }

    // Not on this Mac: its download page.
    private static func openApp(_ p: String) {
        let ws = NSWorkspace.shared
        if let url = Provider.appIds(p).lazy.compactMap({ ws.urlForApplication(withBundleIdentifier: $0) }).first {
            ws.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, e in if let e { log("open \(p): \(e.localizedDescription)") } }
        } else {
            ws.open(Provider.download(p))
        }
    }

    func drawQuota() {
        if !quotaViews.isEmpty || pairView != nil {
            let cache = quotaCache()
            pairView?.update(cache)
            quotaViews.forEach { $0.update(cache) }
        }
        renderActivity()
    }

    // The date of this empty file tells the collector that the limits are being used. Once a minute is enough.
    private func markActivity(_ msg: [String: String]) {
        guard msg["event"] != "Demo", msg["session"]?.hasPrefix("demo") != true, Date().timeIntervalSince(marked) > 60 else { return }
        marked = Date()
        try? Data().write(to: Paths.activity)
    }

    // The time, as the minute turns.
    private func scheduleLocal() {
        let wait = 60.02 - Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
        fastTick?.invalidate()
        fastTick = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in self?.corner?.tick(); self?.scheduleLocal() }
    }

    // MARK: the Mac's own Touch Bar mode

    static let tbDomain = "com.apple.touchbar.agent" as CFString

    func setSystemMode(_ mode: String) {
        let cur = CFPreferencesCopyAppValue("PresentationModeGlobal" as CFString, App.tbDomain) as? String
        guard cur != mode else { return }
        CFPreferencesSetAppValue("PresentationModeGlobal" as CFString, mode as CFString, App.tbDomain)
        CFPreferencesAppSynchronize(App.tbDomain)
        restartControlStrip()
        log("system Touch Bar mode \(cur ?? "nil") -> \(mode)")
    }

    // On quit, give the user back their own Touch Bar mode, saved by install.sh before its first change.
    // This used to set mode "app", the mode without the Control Strip, so brightness and volume disappeared after quitting.
    // A key missing from the backup (or no backup at all) is removed, so macOS uses its own default (with the Control Strip).
    func restoreUserSettings() {
        let backup = Paths.support.appendingPathComponent("backup/touchbar.agent.plist")
        let saved = (try? Data(contentsOf: backup))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] } ?? [:]
        let mode: CFPropertyList? = saved["PresentationModeGlobal"].map { $0 as AnyObject }
        CFPreferencesSetAppValue("PresentationModeGlobal" as CFString, mode, App.tbDomain)
        CFPreferencesAppSynchronize(App.tbDomain)
        restartControlStrip()
        log("user Touch Bar settings restored")
    }

    func restartControlStrip() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = ["ControlStrip"]
        try? p.run()
        p.waitUntilExit()
    }

    // The collector writes the cache atomically (rename), so watch the folder, not the file.
    func watchQuota() {
        try? FileManager.default.createDirectory(at: Paths.quotaDir, withIntermediateDirectories: true)
        let fd = open(Paths.quotaDir.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename], queue: .main)
        // One poll writes several files: read them once, when it is over.
        src.setEventHandler { [weak self] in
            guard let self, !self.cacheChanged else { return }
            self.cacheChanged = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.cacheChanged = false; self.drawQuota(); self.corner?.update(MonitorData.load()) }
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        quotaWatch = src
    }

    // MARK: Control Strip icon and menu bar menu

    // The usage bar in short: used, left and the time marker.
    static let trayIcon = NSImage(size: NSSize(width: 32, height: 14), flipped: false) { r in
        let track = NSRect(x: 0, y: r.midY - 1.5, width: r.width, height: 3)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: track, xRadius: 1.5, yRadius: 1.5).addClip()
        NSColor(white: 1, alpha: 0.38).setFill()
        track.fill()
        NSColor.white.setFill()
        NSRect(x: 0, y: track.minY, width: r.width * 0.45, height: 3).fill()
        NSGraphicsContext.restoreGraphicsState()
        let tick = NSRect(x: r.width * 0.68 - 1, y: 0, width: 2, height: r.height)
        tick.insetBy(dx: -1.5, dy: 0).fill(using: .clear)
        NSColor.white.setFill()
        NSBezierPath(roundedRect: tick, xRadius: 1, yRadius: 1).fill()
        return true
    }

    func setupTray() {
        let item = NSCustomTouchBarItem(identifier: NSTouchBarItem.Identifier(App.trayId))
        let button = NSButton(image: Self.trayIcon, target: self, action: #selector(reapply))
        button.setAccessibilityLabel("Touch Bar AI Sidekick")
        item.view = button
        trayItem = item
        PrivateTB.addTrayItem(item)
    }

    func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let icon = Self.trayIcon.copy() as! NSImage
        icon.isTemplate = true
        icon.accessibilityDescription = "Touch Bar AI Sidekick"
        item.button?.image = icon
        let m = NSMenu()
        m.delegate = self
        let add = { (title: String, action: Selector, key: String) -> NSMenuItem in
            let i = m.addItem(withTitle: title, action: action, keyEquivalent: key)
            i.target = self
            return i
        }
        _ = add("Show on Touch Bar", #selector(reapply), "")
        cityItem = add("Choose City (Weather Display)…", #selector(chooseCity), "")
        _ = add("Quit", #selector(quit), "q")
        item.menu = m
        statusItem = item
    }

    // The city is only for who did not allow the location. The prototype asks for no permission, so it always offers it.
    func menuNeedsUpdate(_ menu: NSMenu) { cityItem?.isHidden = !prototype && location?.denied != true }

    private static let citySkipped = "citySkipped"

    @objc func chooseCity() {
        if cityWindow == nil {
            cityWindow = CityWindow { [weak self] city in
                self?.cityWindow = nil
                guard let city else { UserDefaults.standard.set(true, forKey: App.citySkipped); return }
                if Place.save(lat: city.lat, lon: city.lon, source: Place.city) { refreshQuota() }
                log("city chosen")
            }
        }
        cityWindow?.show()
    }

    @objc func quit() {
        if let b = bar { PrivateTB.dismiss(b) }
        if let t = trayItem { PrivateTB.removeTrayItem(t) }
        PrivateTB.setControlStripPresence(App.trayId, false)
        if !prototype { restoreUserSettings() }
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ n: Notification) {
        if let b = bar { PrivateTB.dismiss(b) }
        PrivateTB.setControlStripPresence(App.trayId, false)
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
