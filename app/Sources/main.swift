// TouchBar Layers — Touch Bar rendering adapter.
// Draws the selected profile over the system Touch Bar. The Native profile removes
// our bar and gives the Touch Bar back to the system and the active app.
//
// The profile is changed from outside: tbl-switch.sh writes state.json and posts the Darwin notification
// com.touchbarlayers.profile-changed. The Fn key is left alone.

import AppKit
import notify

// Item wrapper: short and long press from the configuration.
final class TapView: NSView {
    let onTap: ActionConfig?
    let onLong: ActionConfig?
    var takesTap: (NSGestureRecognizer) -> Bool = { _ in false }   // the content's own use for a tap

    init(content: NSView, onTap: ActionConfig?, onLong: ActionConfig?) {
        self.onTap = onTap
        self.onLong = onLong
        super.init(frame: .zero)
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            content.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 30),
        ])
        if onTap != nil {
            let g = NSClickGestureRecognizer(target: self, action: #selector(tap(_:)))
            g.allowedTouchTypes = .direct
            addGestureRecognizer(g)
        }
        if onLong != nil {
            let g = NSPressGestureRecognizer(target: self, action: #selector(long(_:)))
            g.allowedTouchTypes = .direct
            g.minimumPressDuration = 0.6
            addGestureRecognizer(g)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc func tap(_ g: NSGestureRecognizer) { if !takesTap(g) { Actions.run(onTap) } }
    @objc func long(_ g: NSPressGestureRecognizer) { if g.state == .began { Actions.run(onLong) } }
}

final class App: NSObject, NSApplicationDelegate, NSTouchBarDelegate {
    static let trayId = "com.touchbarlayers.tray"
    let notifyName = "com.touchbarlayers.profile-changed"
    let approvals = Approvals()
    let calls = Calls()
    // During the demo only its own made-up call shows.
    private var call: CallState? { demo.map(\.call) ?? calls.state }
    var activities = Dictionary(uniqueKeysWithValues: Provider.all.map { ($0, Activity()) })
    var slot: FadeSlot?
    private var slotViews: [String: NSView] = [:]
    private var quotaItem: ItemConfig?
    private var approvalKey: String?
    private var approvalViews: [ObjectIdentifier: NSView] = [:]   // one for each meter: a view has a single place
    private var callViews: [ObjectIdentifier: CallView] = [:]
    // The layout's own assistant; the meter moves to the other one while that is the one in use.
    var configured: String { profile(active)?.items?.first { $0.type == "quota" }?.provider ?? "claude" }
    private var shownSlot = ""
    private var shownProvider = ""
    // shortcut: with both assistants working, the one with the latest event is shown; upgrade when the bar can hold two.
    var provider: String {
        if let p = approvals.provider { return p }
        if call != nil { return "claude" }
        let busy = Provider.all.filter { activities[$0]!.state() != .idle }
        if let p = busy.max(by: { activities[$0]!.lastEvent < activities[$1]!.lastEvent }) { return p }
        if !Provider.isOpen(configured), let p = Provider.all.first(where: { meterReady($0) }) { return p }
        return configured
    }
    // An open app is enough for the layout's own assistant; the other one also needs limits to show.
    private func meterReady(_ p: String) -> Bool {
        Provider.isOpen(p) && (p == configured || QuotaLogic.load()?.providers?[p]?.windows?.isEmpty == false)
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
        var layer: String   // the one to go back to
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
            demo = Demo(activities: activities, layer: active)
            for p in Provider.all { activities[p]!.reset() }
            QuotaView.demoPage = .week
            QuotaLogic.steady = true
            QuotaView.forgetNotices()
            if let main = config.profiles.first(where: { $0.items?.contains { $0.type == "quota" } ?? false }), main.id != active { active = main.id; apply() }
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
        case "dial": miniViews.forEach { showPress($0.micButton) }; demo!.call = CallState(connecting: true)
        case "calllocked": demo!.call = CallState(locked: true)
        case "mute", "unmute", "hangup":
            miniViews.forEach { showPress(step == "hangup" ? $0.mainButton : $0.micButton) }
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
        case "layer": wipe(to: msg["over"] ?? "")
        case "vpn": vpnViews.forEach { dissolve($0); $0.update(on: true) }
        case "page0", "page1", "page2", "page3": miniViews.forEach { $0.show(page: Int(step.suffix(1))) }
        case "pt", "es", "en": demoLanguage = step
        default: break
        }
        refreshQuota()
    }

    // Leaves and arrives slowly, with no jolt in between.
    private static func ease(_ x: Double) -> Double { x * x * x * (x * (6 * x - 15) + 10) }

    // The whole bar closes at the left and opens from there as another layer.
    private func wipe(to id: String) {
        guard profile(id) != nil, id != active, !entering else { return }
        let curtain = { [weak self] (opening: Bool) in
            guard let self, let bar = self.bar else { return }
            let views = bar.defaultItemIdentifiers.compactMap { bar.item(forIdentifier: $0)?.view }
            let at = views.map { $0.convert($0.bounds, to: nil) }
            let start = at.map(\.minX).min() ?? 0, span = (at.map(\.maxX).max() ?? 0) - start
            for (v, r) in zip(views, at) { v.alphaValue = 1; FadeSlot.curtain(v, span: span, x: r.minX - start, opening: opening) }
            if opening { DispatchQueue.main.asyncAfter(deadline: .now() + FadeSlot.wipeTime) { views.forEach { $0.layer?.mask = nil } } }
        }
        entering = true
        curtain(false)
        DispatchQueue.main.asyncAfter(deadline: .now() + FadeSlot.wipeTime) { [weak self] in
            guard let self else { return }
            // The demo can end halfway.
            if self.demo != nil {
                self.active = id
                self.apply(inPlace: true)
                // Made now, not when the bar gets to them.
                self.bar?.defaultItemIdentifiers.forEach { _ = self.bar?.item(forIdentifier: $0) }
                self.batteryViews.forEach { $0.show(84) }
            }
            // The new items need a moment to find their places.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { self.entering = false; curtain(true) }
        }
    }

    private func demoFrame() {
        guard demo != nil else { return }
        for (k, t) in demo!.tweens {
            let x = t.time > 0 ? min(1, Date().timeIntervalSince(t.start) / t.time) : 1
            demo!.values[k] = t.from + (t.to - t.from) * App.ease(x)
            if x >= 1 { demo!.tweens[k] = nil }
        }
        if demo!.tweens.isEmpty { demoTimer?.invalidate(); demoTimer = nil }
        if let used = demo!.values["claude.context"], used > 0 { activities["claude"]!.setContext(session: "demo", used: Int(used), limit: 400_000) }
        refreshQuota()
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
        miniViews.forEach { $0.show(page: nil) }
        if d.font { toggleFont() }
        if d.layer != active { active = d.layer; apply() }
        refreshQuota()
    }

    private func quotaCache() -> QuotaCache? {
        guard let demo else { return QuotaLogic.load() }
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

    var config = Config(defaultProfile: "a", profiles: [])
    var active = "a"
    var bar: NSTouchBar?
    var trayItem: NSCustomTouchBarItem?
    var statusItem: NSStatusItem?
    var notifyToken: Int32 = 0
    var quotaViews: [QuotaView] = []
    var valueViews: [ValueView] = []
    var clockViews: [ClockView] = []
    var miniViews: [MiniStatusView] = []
    var vpnViews: [VPNView] = []
    var batteryViews: [BatteryView] = []
    var diskViews: [DiskView] = []
    var weatherIcons: [WeatherIconView] = []
    var fastTick: Timer?
    var location: LocationTracker?
    var quotaWatch: DispatchSourceFileSystemObject?
    var tick: Timer?
    private var beat: Timer?
    private var checkingVPN = false
    private var menu: MenuView?
    private var main: MainView?
    private var turning = false   // the menu is coming in or going away
    private var made = 0   // the bar keeps the items it made, so each time they get new names
    // Started by scripts/prototype.sh in place of the installed app, which comes back after it.
    private let prototype = ProcessInfo.processInfo.environment["TBL_PROTOTYPE"] != nil
    private var entering = false   // the new layer waits, hidden, for the wipe to open
    private var marked = Date.distantPast
    private var cacheChanged = false

    func applicationDidFinishLaunching(_ n: Notification) {
        guard PrivateTB.available else { log("private Touch Bar API not available"); NSApp.terminate(nil); return }
        loadConfig()
        active = readState() ?? config.defaultProfile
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
        calls.canDial = { [weak self] in self?.miniViews.contains { $0.canDial } == true }
        calls.start()

        notify_register_dispatch(notifyName, &notifyToken, DispatchQueue.main) { [weak self] _ in self?.reloadState() }
        NotificationCenter.default.addObserver(forName: .tblSwitchProfile, object: nil, queue: .main) { [weak self] n in
            guard let self, let id = n.object as? String else { return }
            self.select(id)
        }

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
                    else if name == NSWorkspace.didLaunchApplicationNotification { Actions.run(ActionConfig(action: "refreshQuota")) }
                    self.renderActivity()
                }
            }
        }
        ws.addObserver(self, selector: #selector(reapply), name: NSWorkspace.didWakeNotification, object: nil)
        // After sleep, ask for fresh data right away, before the old data turns gray.
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.location?.refresh()
            Actions.run(ActionConfig(action: "refreshQuota"))
        }
        ws.addObserver(self, selector: #selector(reapply), name: NSWorkspace.screensDidWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(reapply), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)

        watchQuota()
        // Every 30 s, recalculate the time to reset and staleness (no redraw if nothing changed).
        tick = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in Provider.refreshOpen(); self?.refreshQuota(); self?.refreshMonitorData() }
        tick?.tolerance = 3
        // The prototype uses the place the installed app found, so macOS does not ask again.
        if LocationTracker.enabledInSettings(), !prototype { location = LocationTracker(); location?.start() }

        // The installer turns it on again to start the app.
        if !prototype, !Prefs.autostart { App.setAutostart(false) }
        apply()
        log("started, profile=\(active)")
    }

    // MARK: config and state

    func loadConfig() {
        do {
            config = try JSONDecoder().decode(Config.self, from: Data(contentsOf: Paths.config))
        } catch {
            log("config load failed: \(error.localizedDescription); using built-in")
            config = Config(defaultProfile: "a", profiles: [
                ProfileConfig(id: "native", name: "Native", native: true, systemMode: nil, items: nil),
            ])
        }
    }

    func profile(_ id: String) -> ProfileConfig? { config.profiles.first { $0.id == id } }

    func readState() -> String? {
        guard let d = try? Data(contentsOf: Paths.state),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let p = o["activeProfile"] as? String, profile(p) != nil else { return nil }
        return p
    }

    func writeState() {
        try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
        let o: [String: Any] = ["activeProfile": active, "restoreLastProfileOnStartup": true]
        if let d = try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted]) {
            try? d.write(to: Paths.state, options: .atomic)
        }
    }

    func reloadState() {
        loadConfig()
        active = readState() ?? active
        log("switch request -> \(active)")
        apply()
    }

    func select(_ id: String) {
        guard profile(id) != nil else { return }
        active = id
        demo?.layer = id
        writeState()
        apply()
    }

    @objc func reapply() {
        log("reapply (\(active))")
        apply()
    }

    // MARK: rendering

    // inPlace: the bar stays open and only its items change, so the Control Strip does not move.
    func apply(inPlace: Bool = false) {
        let open = inPlace ? bar : nil
        if open == nil, let old = bar { PrivateTB.dismiss(old); bar = nil }
        quotaViews = []; valueViews = []; clockViews = []; vpnViews = []; batteryViews = []; diskViews = []; weatherIcons = []; miniViews = []
        menu = nil; main = nil; turning = false; made += 1
        slot = nil; slotViews = [:]; shownSlot = ""; quotaItem = nil; approvalKey = nil; approvalViews = [:]; callViews = [:]
        updateStatusMenu()
        scheduleLocal()
        let p = profile(active)
        setSystemMode(p?.native == true ? (p?.systemMode ?? "app") : "appWithControlStrip")
        guard let p, p.native != true else {
            PrivateTB.setControlStripPresence(App.trayId, false)
            return
        }
        let b = open ?? NSTouchBar()
        b.delegate = self
        // The flexibleSpace type is the system flexible space: it pushes blocks to the edges and the center.
        // Skip icons of apps that are not on this Mac (the default layout is the same for everyone).
        let meter = p.items?.firstIndex { $0.type == "quota" }
        b.defaultItemIdentifiers = App.isMain(p) ? [.init("tbl.\(p.id).\(made).main")] : (p.items ?? []).enumerated().compactMap { i, it in
            // One meter serves both assistants.
            if it.type == "quota", i != meter { return nil }
            if it.type == "appIcon", let app = it.app, !FileManager.default.fileExists(atPath: app) { return nil }
            return it.type == "flexibleSpace" ? .flexibleSpace : NSTouchBarItem.Identifier("tbl.\(p.id).\(made).\(i)")
        }
        bar = b
        if open != nil { return }
        PrivateTB.setControlStripPresence(App.trayId, true)
        PrivateTB.present(b, placement: placement, trayId: App.trayId)
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier id: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        guard let p = profile(active), let items = p.items else { return nil }
        if id.rawValue.hasSuffix(".main") {
            let mini = makeCorner(dials: true)
            let v = MainView(left: makeSlot(items.first { $0.type == "quota" }!), right: TapView(content: mini, onTap: nil, onLong: nil))
            main = v
            let item = NSCustomTouchBarItem(identifier: id)
            item.view = v
            if entering { v.alphaValue = 0 }
            return item
        }
        guard let idx = id.rawValue.split(separator: ".").last.flatMap({ Int($0) }), idx < items.count else { return nil }
        let cfg = items[idx]
        if cfg.type == "quota" {
            let s = makeSlot(cfg)
            let item = NSCustomTouchBarItem(identifier: id)
            item.view = s
            if entering { s.alphaValue = 0 }
            return item
        }
        let content: NSView
        switch cfg.type ?? "text" {
        case "appIcon":
            // With a set width the icon is centered in its cell; wider cells put icons further apart.
            let side: CGFloat = 24
            let iv = NSImageView()
            if let path = cfg.app { iv.image = NSWorkspace.shared.icon(forFile: URL(fileURLWithPath: path).resolvingSymlinksInPath().path) } // no alias badge
            iv.imageScaling = .scaleProportionallyUpOrDown
            iv.translatesAutoresizingMaskIntoConstraints = false
            iv.widthAnchor.constraint(equalToConstant: side).isActive = true
            iv.heightAnchor.constraint(equalToConstant: side).isActive = true
            if cfg.width != nil {
                let box = NSView()
                box.addSubview(iv)
                iv.centerXAnchor.constraint(equalTo: box.centerXAnchor).isActive = true
                iv.centerYAnchor.constraint(equalTo: box.centerYAnchor).isActive = true
                box.heightAnchor.constraint(equalToConstant: 30).isActive = true
                content = box
            } else {
                content = iv
            }
        case "value":
            let v = ValueView(label: cfg.label ?? "", source: cfg.source ?? "", format: cfg.format ?? "rate")
            v.update(MonitorData.load())
            valueViews.append(v)
            content = v
        case "weatherIcon":
            let w = WeatherIconView(); w.update(MonitorData.load()); weatherIcons.append(w); content = w
        case "miniStatus":
            // Only where the call's own buttons can show.
            content = makeCorner(dials: p.items?.contains { $0.type == "quota" } == true)
        case "clock":
            let c = ClockView(); c.update(); clockViews.append(c); content = c
        case "vpn":
            let v = VPNView(); v.update(on: false); vpnViews.append(v); refreshVPN(); content = v
        case "disk":
            let dv = DiskView(); dv.update(); diskViews.append(dv); content = dv
        case "battery":
            let b = BatteryView(); b.update(); batteryViews.append(b); content = b
        default:
            let label = NSTextField(labelWithString: cfg.text ?? "")
            label.font = tileFont
            label.textColor = cfg.color == nil ? tileGray : color(cfg.color)
            content = label
        }
        if let w = cfg.width { content.widthAnchor.constraint(equalToConstant: w).isActive = true }
        let item = NSCustomTouchBarItem(identifier: id)
        let tap = TapView(content: content, onTap: cfg.onTap, onLong: cfg.onLongPress)
        item.view = tap
        if entering { tap.alphaValue = 0 }
        return item
    }

    // The assistants' layer: the limits and the corner, in one piece, so that the menu opens over them and the gear never leaves.
    // shortcut: a layer with other tiles next to these has no menu; it goes away with the other layers.
    private static func isMain(_ p: ProfileConfig) -> Bool { p.items?.compactMap(\.type).filter { $0 != "flexibleSpace" } == ["quota", "miniStatus"] }

    // One place for the meter, the approve buttons and the ones that open an assistant.
    private func makeSlot(_ cfg: ItemConfig) -> FadeSlot {
        quotaItem = cfg
        let s = FadeSlot(slotView())
        slot = s
        DispatchQueue.main.async { [weak self] in self?.renderActivity() }
        return s
    }

    private func makeCorner(dials: Bool) -> MiniStatusView {
        let m = MiniStatusView(press: dials ? { [weak self] in
            guard let self, self.demo == nil else { return }
            if $0 != .menu { self.calls.press($0) } else if self.menu == nil { self.openMenu() } else { self.closeMenu() }
        } : nil)
        m.update(call: call)
        miniViews.append(m)
        return m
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
        default:
            let qv = QuotaView(provider: p)
            qv.update(quotaCache())
            quotaViews.append(qv)
            let row = NSStackView(views: bothOpen ? [ProviderIcon(p), qv] : [qv])
            row.spacing = 10
            let own = p == configured ? quotaItem?.onTap : ActionConfig(action: "launchApp", app: Provider.appIds(p).first)
            let tap = TapView(content: row, onTap: own, onLong: quotaItem?.onLongPress)
            tap.takesTap = { [weak qv] in qv?.turn(at: $0) ?? false }
            if let w = quotaItem?.width { qv.widthAnchor.constraint(equalToConstant: w).isActive = true }
            v = tap
        }
        slotViews[mode] = v
        return v
    }

    private func slotMode(_ p: String) -> String { assistantOpen ? "meter-\(p)\(bothOpen ? "-icon" : "")" : approvals.waiting ? "approve" : "open" }

    // SF Mono <-> SF Sans, fading the bar out and back in.
    func toggleFont() {
        UserDefaults.standard.set(!UserDefaults.standard.bool(forKey: sansFontKey), forKey: sansFontKey)
        log("font: \(UserDefaults.standard.bool(forKey: sansFontKey) ? "SF Sans" : "SF Mono")")
        let views = { [weak self] () -> [NSView] in self?.barViews ?? [] }
        fade(views(), to: 0, 0.2) {
            self.apply()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                views().forEach { $0.wantsLayer = true; $0.alphaValue = 0 }
                self.fade(views(), to: 1, 0.2)
            }
        }
    }

    private var barViews: [NSView] { bar.map { b in b.defaultItemIdentifiers.compactMap { b.item(forIdentifier: $0)?.view } } ?? [] }

    private func fade(_ views: [NSView], to alpha: CGFloat, _ time: TimeInterval, then done: @escaping () -> Void = {}) {
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = time
            views.forEach { $0.animator().alphaValue = alpha }
        }, completionHandler: done)
    }

    // MARK: the settings, over the limits. The gear stays where it is and only changes color.

    private func openMenu() {
        guard menu == nil, !turning, let main, let slot, let corner = miniViews.first, !approvals.waiting, call == nil else { return }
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
        guard let m = menu, !turning, let main, let corner = miniViews.first else { return }
        turning = true
        corner.menuOpen = false
        fade([m], to: 0, 0.1) { [weak self] in
            guard let self, self.menu === m else { return }
            self.turning = false
            self.menu = nil
            m.removeFromSuperview()
            if m.changed, let cfg = self.quotaItem {
                self.quotaViews = []; self.slotViews = [:]; self.shownSlot = ""; self.approvalKey = nil; self.approvalViews = [:]; self.callViews = [:]
                main.left = self.makeSlot(cfg)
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
        // A request or a call needs its buttons.
        if approvals.waiting || call != nil || demo != nil { closeMenu() }
        miniViews.forEach { $0.update(call: call) }
        let shown = "\(slotMode(provider)) \(approvalKey ?? "")"
        let target = slot != nil && shown != shownSlot ? slotView() : nil
        // A tap meant for ✓ or ✕ must not also be taken by the meter's own tap.
        slotViews.values.compactMap { $0 as? TapView }.flatMap(\.gestureRecognizers).forEach { $0.isEnabled = !approvals.waiting }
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
            slot?.show(target, wipe: assistantOpen && shownSlot.hasPrefix("meter-") && shownProvider != provider)
            shownSlot = shown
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

    // Not on this Mac: its download page.
    @objc private func openAssistant(_ sender: NSButton) {
        guard let p = sender.identifier?.rawValue else { return }
        let ws = NSWorkspace.shared
        if let url = Provider.appIds(p).lazy.compactMap({ ws.urlForApplication(withBundleIdentifier: $0) }).first {
            ws.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        } else {
            ws.open(Provider.download(p))
        }
    }

    func refreshQuota() {
        if !quotaViews.isEmpty {
            let cache = quotaCache()
            quotaViews.forEach { $0.update(cache) }
        }
        renderActivity()
    }

    func refreshMonitorData() {
        guard !valueViews.isEmpty || !weatherIcons.isEmpty || !miniViews.isEmpty else { return }
        let d = MonitorData.load()
        valueViews.forEach { $0.update(d) }
        weatherIcons.forEach { $0.update(d) }
        miniViews.forEach { $0.update(d) }
    }

    func refreshLocal() {
        clockViews.forEach { $0.update() }
        miniViews.forEach { $0.tick() }
        diskViews.forEach { $0.update() }
        if demo != nil { return }
        batteryViews.forEach { $0.update() }
        refreshVPN()
    }

    // The date of this empty file tells the collector that the limits are being used. Once a minute is enough.
    private func markActivity(_ msg: [String: String]) {
        guard msg["event"] != "Demo", msg["session"]?.hasPrefix("demo") != true, Date().timeIntervalSince(marked) > 60 else { return }
        marked = Date()
        try? Data().write(to: Paths.activity)
    }

    // It runs two system tools, so never on the main thread.
    private func refreshVPN() {
        guard !vpnViews.isEmpty, !checkingVPN else { return }
        checkingVPN = true
        DispatchQueue.global(qos: .utility).async {
            let on = VPNState.isOn()
            DispatchQueue.main.async { [weak self] in
                self?.checkingVPN = false
                self?.vpnViews.forEach { $0.update(on: on) }
            }
        }
    }

    // VPN, battery and disk: every 5 s. A layer with only the time: once a minute, as the minute turns.
    private func scheduleLocal() {
        let polls = profile(active)?.items?.contains { ["vpn", "battery", "disk"].contains($0.type) } ?? false
        let wait = polls ? 5 : 60.02 - Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
        fastTick?.invalidate()
        fastTick = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in self?.refreshLocal(); self?.scheduleLocal() }
    }

    // MARK: standard Touch Bar modes (System profile = expanded Control Strip)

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
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.cacheChanged = false; self.refreshQuota(); self.refreshMonitorData() }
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
        button.setAccessibilityLabel("TouchBar Layers")
        item.view = button
        trayItem = item
        PrivateTB.addTrayItem(item)
    }

    func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateStatusMenu()
    }

    func updateStatusMenu() {
        guard let si = statusItem else { return }
        si.button?.title = "TB·\(profile(active)?.name ?? active)"
        let m = NSMenu()
        for p in config.profiles {
            let it = NSMenuItem(title: p.name, action: #selector(pick(_:)), keyEquivalent: "")
            it.representedObject = p.id
            it.target = self
            it.state = p.id == active ? .on : .off
            m.addItem(it)
        }
        m.addItem(.separator())
        let q = NSMenuItem(title: L("Quit (restore the standard Touch Bar)"), action: #selector(quit), keyEquivalent: "q")
        q.target = self
        m.addItem(q)
        si.menu = m
    }

    @objc func pick(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { select(id) }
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
