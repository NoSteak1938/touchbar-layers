// Views for the activity indicator, and the fade used for every layout change on the bar.
import AppKit
import QuartzCore

// Holds one view at a time; changing it fades the old one out and the new one in, or wipes, closing at the left and opening from there.
final class FadeSlot: NSView {
    private var current: NSView
    private var next: NSView?
    private(set) var leaving: NSView?   // being wiped out: it must keep still
    static let wipeTime: TimeInterval = 0.5, edge: CGFloat = 28   // of each half of the wipe, whose edge is soft

    private let duration: TimeInterval   // of each half of the fade

    init(_ view: NSView, duration: TimeInterval = 0.2) {
        current = view
        self.duration = duration
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        pin(view)
    }
    required init?(coder: NSCoder) { fatalError() }

    // Like a curtain: the edge goes left over the old view, then back to the right uncovering the new one.
    private func wipe(to view: NSView) {
        let old = current
        leaving = old
        next = view
        view.alphaValue = 1
        // The old view keeps its own width, so the two do not pull at each other.
        NSLayoutConstraint.deactivate(constraints.filter { $0.firstItem === old && $0.firstAttribute == .trailing })
        let width = old.frame.width
        old.widthAnchor.constraint(equalToConstant: width).isActive = true
        pin(view)
        layoutSubtreeIfNeeded()
        let span = max(width, view.frame.width)
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            old.layer?.mask = nil
            view.layer?.mask = nil
            old.removeFromSuperview()
            old.constraints.filter { $0.firstItem === old && $0.secondItem == nil && $0.firstAttribute == .width }.forEach { $0.isActive = false }
            guard let self else { return }
            self.leaving = nil
            self.current = view
            let wanted = self.next
            self.next = nil
            if let wanted, wanted !== view { self.show(wanted) }
        }
        FadeSlot.curtain(old, span: span, opening: false)
        FadeSlot.curtain(view, span: span, opening: true, delay: FadeSlot.wipeTime)
        CATransaction.commit()
    }

    // One half of the wipe over `span` points, for a view that starts at `x` in them.
    static func curtain(_ v: NSView, span: CGFloat, x: CGFloat = 0, opening: Bool, delay: TimeInterval = 0) {
        let left = -edge - x, right = span + edge - x
        // Wide enough to cover the view from both sides; the soft edge is in the middle.
        let mask = CAGradientLayer(), full = 2 * (span + edge)
        mask.colors = [NSColor.white.cgColor, NSColor.clear.cgColor]
        mask.startPoint = CGPoint(x: 0, y: 0.5); mask.endPoint = CGPoint(x: 1, y: 0.5)
        mask.locations = [NSNumber(value: 0.5 - edge / 2 / full), NSNumber(value: 0.5 + edge / 2 / full)]
        mask.bounds = CGRect(x: 0, y: 0, width: full, height: 60)
        mask.position = CGPoint(x: opening ? right : left, y: 15)
        let move = CABasicAnimation(keyPath: "position.x")
        move.fromValue = opening ? left : right; move.toValue = mask.position.x
        move.duration = wipeTime
        move.beginTime = CACurrentMediaTime() + delay
        move.fillMode = .backwards
        move.timingFunction = CAMediaTimingFunction(controlPoints: 0.6, 0, 0.3, 1)
        v.wantsLayer = true
        v.layer?.mask = mask
        mask.add(move, forKey: "wipe")
    }

    private func pin(_ v: NSView) {
        v.wantsLayer = true
        v.translatesAutoresizingMaskIntoConstraints = false
        addSubview(v)
        NSLayoutConstraint.activate([
            v.leadingAnchor.constraint(equalTo: leadingAnchor),
            v.trailingAnchor.constraint(equalTo: trailingAnchor),
            v.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 30),
        ])
    }

    func show(_ view: NSView, wipe: Bool = false) {
        if window == nil {   // not on the bar: nothing to see, so it is ready before it fades in as a whole
            next = nil
            guard view !== current else { return }
            current.removeFromSuperview()
            current = view
            view.alphaValue = 1
            pin(view)
            return
        }
        if next != nil { next = view; return }   // already fading out: just change the destination
        if view === current { return }
        if wipe, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { self.wipe(to: view); return }
        next = view
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = duration
            current.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, let v = self.next else { return }
            self.next = nil
            self.current.removeFromSuperview()
            self.current = v
            v.alphaValue = 0
            self.pin(v)
            NSAnimationContext.runAnimationGroup { c in
                c.duration = self.duration
                v.animator().alphaValue = 1
            }
        })
    }
}

// The usage bar in short: used, left and the time marker.
let trayIcon = NSImage(size: NSSize(width: 32, height: 14), flipped: false) { r in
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

// "Back", in the menu and in the meter: as tall as the digits beside it and with the weight of the icons, not the small one of the font.
let backArrow = NSImage(size: NSSize(width: 6, height: 10), flipped: false) { r in
    let p = NSBezierPath()
    p.lineWidth = 1.5
    p.lineCapStyle = .round
    p.lineJoinStyle = .round
    p.move(to: NSPoint(x: r.maxX - 1, y: r.maxY - 1))
    p.line(to: NSPoint(x: r.minX + 1, y: r.midY))
    p.line(to: NSPoint(x: r.maxX - 1, y: r.minY + 1))
    tileGray.setStroke()
    p.stroke()
    return true
}

// For a change of color in place: the old look dissolves into the new one.
func dissolve(_ view: NSView, _ time: TimeInterval = 0.4) {
    guard view.window != nil else { return }
    let t = CATransition()
    t.type = .fade
    t.duration = time
    view.layer?.add(t, forKey: "dissolve")
}

// For the slow animations that run while the assistant works: half the drawing, and no visible difference.
private let calmRate = CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)

// The divider before the activity: a thin bar that turns into a dot while the assistant drives the screen (it pulses)
// and during a voice call (it breathes, slower; gray and still when muted).
final class DividerView: NSView {
    enum Mode { case rest, working, controlling, call, muted }
    private var isDot: Bool { [.controlling, .call, .muted].contains(mode) }
    var mode = Mode.rest {
        didSet { if oldValue != mode { dissolve(self); needsDisplay = true; animate() } }
    }
    private let accent: Accent
    private var morph: CGFloat = 0   // 0 bar, 1 circle
    private var timer: Timer?

    init(accent: Accent) {
        self.accent = accent
        super.init(frame: .zero)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: 11, height: 20) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        animate()
    }

    private func animate() {
        timer?.invalidate()
        layer?.removeAnimation(forKey: "pulse")
        let target: CGFloat = isDot ? 1 : 0
        if window == nil || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { morph = target; needsDisplay = true; return }
        if mode == .controlling || mode == .call {
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 1; pulse.toValue = 0.25
            pulse.duration = mode == .call ? 1.6 : 0.63; pulse.autoreverses = true; pulse.repeatCount = .infinity
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            pulse.preferredFrameRateRange = calmRate
            layer?.add(pulse, forKey: "pulse")
        }
        guard morph != target else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            self.morph = target > self.morph ? min(target, self.morph + 0.11) : max(target, self.morph - 0.11)
            self.needsDisplay = true
            if self.morph == target { t.invalidate() }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let dot: CGFloat = 4.5   // fixed size: only the opacity pulses
        let w = 1.2 + (dot - 1.2) * morph, h = 13 + (dot - 13) * morph
        (mode == .rest ? NSColor(white: 1, alpha: 0.33) : mode == .muted ? tileGray : accent.box).setFill()
        NSBezierPath(roundedRect: NSRect(x: bounds.midX - w / 2, y: bounds.midY - h / 2, width: w, height: h),
                     xRadius: w / 2, yRadius: w / 2).fill()
    }
}

// The activity word, with a band of light crossing it: a lighter copy of the word, seen through a moving mask.
// Core Animation moves the mask, so the app does not redraw anything. Each crossing is its own animation: one that repeats
// forever keeps macOS drawing during the rests too, and that costs more than the rest of the app.
final class SweepLabel: NSView {
    private let base = NSTextField(labelWithString: "")
    private let bright = NSTextField(labelWithString: "")
    private let band = CAGradientLayer()
    private var sweeping = false
    static let crossing = 1.8, period = 3.6   // seconds: one crossing, then a rest of the same length

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        for f in [base, bright] {
            f.font = tileFont
            f.wantsLayer = true
            f.translatesAutoresizingMaskIntoConstraints = false
            addSubview(f)
            NSLayoutConstraint.activate([
                f.leadingAnchor.constraint(equalTo: leadingAnchor), f.trailingAnchor.constraint(equalTo: trailingAnchor),
                f.topAnchor.constraint(equalTo: topAnchor), f.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
        }
        bright.setAccessibilityElement(false)
        band.colors = [NSColor.clear.cgColor, NSColor.white.cgColor, NSColor.clear.cgColor]
        band.startPoint = CGPoint(x: 0, y: 0.5); band.endPoint = CGPoint(x: 1, y: 0.5)
        bright.layer?.mask = band
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ text: String, color: NSColor, light: NSColor, sweep: Bool) {
        if base.stringValue != text { base.stringValue = text; bright.stringValue = text }
        if base.textColor != color { base.textColor = color; bright.textColor = light }
        sweeping = sweep
        bright.isHidden = !sweep || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        // A new word lays itself out; besides that, only the band's animation may need to start or stop.
        if bright.isHidden != (timer == nil) { needsLayout = true }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stop() } else { needsLayout = true }
    }

    private var timer: Timer?
    private var animatedWidth: CGFloat = -1
    private func stop() { timer?.invalidate(); timer = nil; band.removeAllAnimations(); animatedWidth = -1 }
    override func layout() {
        super.layout()
        guard window != nil, sweeping, !bright.isHidden else { stop(); return }
        guard animatedWidth != bounds.width || timer == nil else { return }
        animatedWidth = bounds.width
        CATransaction.begin(); CATransaction.setDisableActions(true)
        band.bounds = CGRect(x: 0, y: 0, width: 44, height: max(bounds.height, 20))
        band.position = CGPoint(x: -30, y: bounds.midY)
        CATransaction.commit()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: SweepLabel.period, repeats: true) { [weak self] _ in self?.cross() }
        cross()
    }

    private func cross() {
        let move = CABasicAnimation(keyPath: "position.x")
        move.fromValue = -30; move.toValue = bounds.width + 30
        move.duration = SweepLabel.crossing
        move.preferredFrameRateRange = calmRate
        band.add(move, forKey: "sweep")
    }
}

// Check + "Done", then a rectangle in the accent color wipes over it once, with the text in white.
final class DoneBox: NSView {
    private var progress: CGFloat = 0
    private var timer: Timer?
    private let accent: Accent
    private let word = L("Done") as NSString

    init(accent: Accent) {
        self.accent = accent
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }

    private var contentWidth: CGFloat { 11 + 7 + word.size(withAttributes: [.font: tileFont]).width }   // check + gap + word
    override var intrinsicContentSize: NSSize { NSSize(width: ceil(contentWidth) + 36, height: 28) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate()
        progress = 0
        guard window != nil else { return }
        let start = Date().addingTimeInterval(0.2)   // after the fade in
        timer = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] t in
            let x = max(0, min(1, Date().timeIntervalSince(start) / 0.35))
            self?.progress = CGFloat(1 - pow(1 - x, 3))
            self?.needsDisplay = true
            if x >= 1 || self == nil { t.invalidate() }
        }
    }

    private func content(_ color: NSColor) {
        let mid = bounds.midY
        let attrs: [NSAttributedString.Key: Any] = [.font: tileFont, .foregroundColor: color]
        let left = (bounds.width - contentWidth) / 2
        let check = NSBezierPath()
        check.lineWidth = 1.6; check.lineCapStyle = .round; check.lineJoinStyle = .round
        check.move(to: NSPoint(x: left, y: mid)); check.line(to: NSPoint(x: left + 4, y: mid - 3.5)); check.line(to: NSPoint(x: left + 11, y: mid + 4))
        color.setStroke(); check.stroke()
        word.draw(at: NSPoint(x: left + 18, y: mid - word.size(withAttributes: attrs).height / 2), withAttributes: attrs)
    }

    override func draw(_ dirtyRect: NSRect) {
        content(tileGray)
        guard progress > 0, let g = NSGraphicsContext.current?.cgContext else { return }
        NSGraphicsContext.saveGraphicsState()
        g.addPath(squircle(bounds))
        g.clip()
        let covered = NSRect(x: 0, y: 0, width: bounds.width * progress, height: bounds.height)
        covered.clip()
        accent.box.setFill(); covered.fill()
        content(.white)
        NSGraphicsContext.restoreGraphicsState()
    }
}

// "1/3": the one shown, of all that are running or waiting. Nothing when it is the only one.
func countText(_ n: Int) -> String? { n > 1 ? "1/\(n)" : nil }

// "Reading  24s" while working, "[✓ Done]  24s" when finished, or a word alone: "Your turn", "Error".
final class ActivityView: NSStackView {
    // Another kind is another view, so it fades in; only the tool words change in place.
    static func kind(_ state: ActivityState) -> String {
        switch state {
        case .idle: return "idle"
        case .working(let w, _): return w == Activity.controlling ? "controlling" : "working"
        case .waiting: return "waiting"
        case .failed(let w): return "failed \(w)"
        case .done: return "done"
        }
    }
    let kind: String
    private let accent: Accent
    private let word = SweepLabel()
    private let time = NSTextField(labelWithString: "")
    private let count = NSTextField(labelWithString: "")

    init(_ state: ActivityState, accent: Accent) {
        kind = ActivityView.kind(state)
        self.accent = accent
        super.init(frame: .zero)
        orientation = .horizontal
        spacing = 8
        alignment = .centerY
        time.font = uiFont(10)
        time.textColor = timeGray
        count.font = uiFont(10)
        count.textColor = timeGray
        addArrangedSubview(kind == "done" ? DoneBox(accent: accent) : word)
        addArrangedSubview(time)
        addArrangedSubview(count)
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(_ state: ActivityState, tasks: Int) {
        var seconds: Int?
        switch state {
        case .idle: return
        case .done(let s): seconds = s
        case .working(let w, let s):
            seconds = s
            let control = w == Activity.controlling
            word.set(L(w), color: control ? accent.text : tileGray, light: control ? accent.light : .white, sweep: true)
        case .waiting: word.set(L(Activity.yourTurn), color: accent.text, light: accent.light, sweep: false)
        case .failed(let w): word.set(L(w), color: .systemYellow, light: .systemYellow, sweep: false)
        }
        let t = seconds.map(Activity.clock) ?? ""
        if time.stringValue != t { time.stringValue = t }
        time.isHidden = t.isEmpty
        let n = countText(tasks) ?? ""
        if count.stringValue != n { count.stringValue = n }
        count.isHidden = tasks < 2
    }
}

// "On call", "Calling" or "Muted". The call's buttons are at the right corner.
final class CallView: NSTextField {
    private let accent: Accent

    init(accent: Accent) {
        self.accent = accent
        super.init(frame: .zero)
        isEditable = false; isBordered = false; drawsBackground = false
        font = tileFont
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(_ c: CallState) {
        let s = L(c.connecting ? "Calling" : c.muted ? "Muted" : "On call")
        guard s != stringValue else { return }
        if !stringValue.isEmpty { dissolve(self) }
        stringValue = s
        textColor = c.muted ? tileGray : accent.text
    }
}

enum CallPress { case shown, dial, mic, end, menu }

// The buttons of the corner. At the left the one that calls, then the microphone; at the right the gear, then the one that hangs up.
final class CallButton: NSImageView {
    private var shown = ""
    var press: () -> Void = {}
    // The lit gear lies over the plain one, so that only its opacity moves, from wherever it is.
    private(set) lazy var lit: NSImageView = {
        let v = NSImageView(image: CallButton.icon("gearshape.fill", .black, size: 14.5, fill: NSColor(white: 0.9, alpha: 1), stroke: nil))
        v.frame = bounds
        v.autoresizingMask = [.width, .height]
        v.wantsLayer = true
        v.alphaValue = 0
        v.setAccessibilityElement(false)
        addSubview(v)
        return v
    }()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func accessibilityPerformPress() -> Bool { press(); return true }

    func show(mic c: CallState?) {
        guard let c else { set("dial", label: "Call Claude", CallButton.bars); return }
        let gray = c.locked || c.connecting, muted = c.muted
        set(gray ? "mic gray" : muted ? "muted" : "mic", label: muted ? "Turn on microphone" : "Turn off microphone",
            gray ? CallButton.locked("mic.fill") : muted ? CallButton.icon("mic.slash.fill", .black, fill: NSColor(white: 0.9, alpha: 1), stroke: nil) : CallButton.icon("mic.fill"))
    }

    func show(main c: CallState?, menuOpen: Bool) {
        guard let c else { showGear(lit: menuOpen); return }
        lit.alphaValue = 0
        set(c.locked ? "end gray" : "end", label: "End call",
            c.locked ? CallButton.locked("phone.down.fill") : CallButton.icon("phone.down.fill", .white, fill: .systemRed, stroke: nil))
    }

    // Lit while the menu is open.
    private func showGear(lit on: Bool) {
        set("gear", label: "Settings", CallButton.icon("gearshape.fill", size: 14.5))
        setAccessibilityLabel(on ? "Close settings" : "Settings")
        let to: CGFloat = on ? 1 : 0
        guard lit.alphaValue != to else { return }
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = lit.layer?.presentation()?.opacity ?? Float(lit.alphaValue)
        a.toValue = to
        a.duration = 0.25
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        lit.alphaValue = to
        if window != nil { lit.layer?.add(a, forKey: "lit") }
    }

    private func set(_ key: String, label: String, _ make: @autoclosure () -> NSImage) {
        guard key != shown else { return }
        if !shown.isEmpty { dissolve(self) }
        shown = key
        image = make()
        setAccessibilityLabel(L(label))
    }

    private static func locked(_ name: String) -> NSImage { icon(name, NSColor(white: 0.42, alpha: 1), stroke: NSColor(white: 1, alpha: 0.24)) }

    private static func icon(_ name: String, _ color: NSColor = NSColor(white: 1, alpha: 0.9), size: CGFloat = 13, fill: NSColor = .black,
                             stroke: NSColor? = NSColor(white: 1, alpha: 0.38)) -> NSImage {
        squircleImage(fill: fill, stroke: stroke) { r in
            guard let s = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: size, weight: .regular).applying(.init(paletteColors: [color]))) else { return }
            s.draw(in: NSRect(x: r.midX - s.size.width / 2, y: r.midY - s.size.height / 2, width: s.size.width, height: s.size.height))
        }
    }

    // The five bars of Claude's own voice button.
    private static var bars: NSImage {
        squircleImage { r in
            NSColor(white: 0.9, alpha: 1).setStroke()
            let bars = NSBezierPath()
            bars.lineWidth = 1.5
            bars.lineCapStyle = .round
            for (i, h) in [0.4, 2.5, 6.4, 2.5, 0.4].enumerated() {
                let x = r.midX + CGFloat(i - 2) * 3.4
                bars.move(to: NSPoint(x: x, y: r.midY - h)); bars.line(to: NSPoint(x: x, y: r.midY + h))
            }
            bars.stroke()
        }
    }
}

// Context of the last conversation: "▬▬▬ 245K/400K", red above 80% of the point where it is compacted.
final class ContextView: NSStackView {
    private let bar = BarView()
    private let text = NSTextField(labelWithString: "")
    private var alarm = false

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        orientation = .horizontal
        spacing = 5
        alignment = .centerY
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.widthAnchor.constraint(equalToConstant: 44).isActive = true
        bar.heightAnchor.constraint(equalToConstant: 20).isActive = true
        text.font = tileFont
        addArrangedSubview(bar)
        addArrangedSubview(text)
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(_ c: ContextUse?) {
        let now = c?.alarm ?? false
        if now != alarm { alarm = now; dissolve(self) }
        bar.fraction = CGFloat(c?.fraction ?? 0)
        bar.fill = alarm ? .systemRed : tileGray
        text.textColor = alarm ? .systemRed : tileGray
        // Known only after the first answer of a conversation.
        let s = c.map { "\(Activity.tokens($0.used))/\(Activity.tokens($0.limit))" } ?? L("Context") + " —"
        if text.stringValue != s { text.stringValue = s }
        setAccessibilityLabel(L("Context") + " " + s)
    }
}
