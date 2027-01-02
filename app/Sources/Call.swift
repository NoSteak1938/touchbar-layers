// A voice call with Claude: starts one, tells whether there is one, mutes and ends it.
//
// The Claude app has no command for this, so its own buttons are pressed through Accessibility. Only while Claude
// uses the microphone or the button that calls is on the bar, and only buttons with the exact names below: nothing else in the window is kept.
// Without the permission the call is still noticed, from the mark that Claude Code leaves in the conversation file.
import AppKit
import ApplicationServices
import CoreAudio

struct CallState: Equatable {
    var muted = false
    var connecting = false   // asked for on the bar, not started yet
    var locked = false   // no permission yet: the buttons are gray and explain it
}

final class Calls {
    var onChange: () -> Void = {}
    var canDial: () -> Bool = { false }   // the button that calls is on the bar
    private(set) var state: CallState? {
        didSet {
            guard oldValue != state else { return }
            log("call: \(state.map { $0.locked ? "locked" : $0.connecting ? "connecting" : $0.muted ? "muted" : "on" } ?? "over")")
            onChange()
        }
    }
    private var timer: Timer?
    private var looking = false
    private var deadline = Date.distantPast   // a call that does not start by then is given up
    private var presses = 0   // what was seen before the last press no longer counts
    // Everything below is used only on this queue: another app answers, and it can be slow.
    private let queue = DispatchQueue(label: "com.touchbaraisidekick.call", qos: .userInitiated)
    private var claude: [AudioObjectID] = []   // its processes, as Core Audio knows them
    private var since: Date?   // the microphone is on
    private var marked = false
    private let buttons = CallButtons()

    private enum Seen { case closed, quiet, unsure, call(CallState) }

    func start() {
        var list = Calls.address(kAudioHardwarePropertyProcessObjectList)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &list, queue) { [weak self] _, _ in self?.refresh() }
        queue.async { self.refresh() }
    }

    // macOS tells when a process comes or goes, but not when a running one turns the microphone on: that is asked for,
    // and only while Claude is open.
    private func refresh() {
        claude = Calls.claudeProcesses()
        DispatchQueue.main.async { self.check() }
    }

    private func again(in seconds: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.check() }
        timer?.tolerance = seconds / 4
    }

    func check() {
        guard !looking else { return }
        looking = true
        let before = presses, connecting = state?.connecting == true && Date() < deadline, ready = canDial()
        queue.async {
            let seen = self.look(connecting: connecting, ready: ready)
            DispatchQueue.main.async {
                self.looking = false
                switch seen {
                case .closed where connecting, .quiet where connecting, .unsure where connecting: self.again(in: 0.25)
                case .closed: self.state = nil; self.timer?.invalidate()
                case .quiet: self.state = nil; self.again(in: 2)
                case .unsure:
                    if self.state?.connecting == true { self.state = nil }
                    self.again(in: 1)
                case .call(let c):
                    if before == self.presses { self.state = c }
                    self.again(in: 1)
                }
            }
        }
    }

    private func look(connecting: Bool, ready: Bool) -> Seen {
        guard claude.contains(where: { Calls.value($0, kAudioProcessPropertyIsRunningInput, UInt32(0)) != 0 }) else {
            since = nil
            marked = false
            if !connecting {
                buttons.forget()
                if !ready || claude.isEmpty { buttons.leave() }
                // Once it is done there is nothing more to ask for, so this check (every 2 s) ends here.
                else if !buttons.prepared, AXIsProcessTrusted() { buttons.prepare() }
            }
            return claude.isEmpty ? .closed : .quiet
        }
        if since == nil { since = Date(); log("call: Claude turned the microphone on") }
        if AXIsProcessTrusted() { return buttons.muted().map { .call(CallState(muted: $0)) } ?? .unsure }
        marked = marked || CallMark.found(since: since!.addingTimeInterval(-2))
        return marked ? .call(CallState(locked: true)) : .unsure
    }

    // Presses "Talk to Claude", in the conversation that is on Claude's screen.
    private func dial() {
        guard state == nil else { return }
        guard let app = CallButtons.app() else { Calls.openClaude(); return }
        guard AXIsProcessTrusted() else { explain(); return }
        // Out of sight, in another Space for example, none of its buttons can be pressed.
        if !app.isActive { Calls.openClaude() }
        deadline = Date().addingTimeInterval(12)
        state = CallState(connecting: true)
        queue.async {
            let done = self.buttons.dial()
            DispatchQueue.main.async {
                if !done { log("call: button not found"); self.state = nil; Calls.openClaude() }
                self.check()
            }
        }
    }

    func press(_ button: CallPress) {
        if button == .shown { check(); return }
        if button == .dial { dial(); return }
        if button == .menu { return }
        let end = button == .end
        guard let now = state, end || !now.connecting else { return }
        if now.locked { explain(); return }
        presses += 1
        deadline = .distantPast
        if !end { state = CallState(muted: !now.muted) }
        queue.async {
            let done = self.buttons.press(end: end, muted: now.muted)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                if !done { log("call: button not found"); Calls.openClaude() }
                self.check()
            }
        }
    }

    // MARK: the permission, asked for only on the first use

    static func notice() -> NSAlert {
        let a = NSAlert()
        a.icon = NSImage(systemSymbolName: "phone.circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 48, weight: .regular).applying(.init(paletteColors: [.white, Provider.accent("claude").box])))
        a.messageText = L("Control calls from the Touch Bar")
        a.informativeText = L("To start, mute and end calls with Claude, macOS requires the Accessibility permission. Touch Bar AI Sidekick uses it only for this.")
        a.addButton(withTitle: L("Continue"))
        a.addButton(withTitle: L("Not now"))
        return a
    }

    private func explain() {
        NSApp.activate(ignoringOtherApps: true)
        if Calls.notice().runModal() == .alertFirstButtonReturn {
            // An update has another signature: macOS shows the old permission as on, and does not accept it. Only ours is removed.
            if let id = Bundle.main.bundleIdentifier {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
                p.arguments = ["reset", "Accessibility", id]
                try? p.run()
                p.waitUntilExit()
            }
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        } else {
            Calls.openClaude()
        }
    }

    private static func openClaude() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: CallButtons.appId) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: Core Audio: which app uses the microphone, not what it hears

    private static func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func value<T>(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ none: T) -> T {
        var a = address(s), v = none, size = UInt32(MemoryLayout<T>.size)
        let result = withUnsafeMutablePointer(to: &v) { AudioObjectGetPropertyData(o, &a, 0, nil, &size, $0) }
        return result == noErr ? v : none
    }

    private static func claudeProcesses() -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var a = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &list) == noErr else { return [] }
        return list.filter { (value($0, kAudioProcessPropertyBundleID, "" as CFString) as String).hasPrefix(CallButtons.appId) }
    }
}

// The buttons in Claude's window.
private final class CallButtons {
    static let appId = "com.anthropic.claudefordesktop"
    static func app() -> NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: appId).first }

    // As in the Claude app, in each of its languages.
    // shortcut: a new name in an update of Claude is not found, and the buttons then only open it; add it here.
    private static let end: Set = ["End call", "Encerrar chamada", "Finalizar llamada", "Terminer l’appel", "Anruf beenden",
                                   "Termina chiamata", "Akhiri panggilan", "कॉल खत्म करें", "通話を終了", "통화 종료"]
    private static let mute: Set = ["Turn off microphone", "Desativar microfone", "Desactivar micrófono", "Désactiver le microphone", "Mikrofon ausschalten",
                                    "Disattiva microfono", "Nonaktifkan mikrofon", "माइक्रोफ़ोन बंद करें", "マイクをオフにする", "마이크 끄기"]
    private static let unmute: Set = ["Turn on microphone", "Ativar microfone", "Activar micrófono", "Activer le microphone", "Mikrofon einschalten",
                                      "Attiva microfono", "Aktifkan mikrofon", "माइक्रोफ़ोन चालू करें", "マイクをオンにする", "마이크 켜기"]

    private static let talk: Set = ["Talk to Claude", "Falar com o Claude", "Hablar con Claude", "Parler à Claude", "Mit Claude sprechen",
                                    "Parla con Claude", "Bicara dengan Claude", "Claude से बात करें", "Claude と話す", "Claude와 대화하기"]

    private var endButton: AXUIElement?, micButton: AXUIElement?
    private var root: AXUIElement?
    private var pid: pid_t = 0
    private var turnedOn = false
    private var misses = 0

    // nil: no call on Claude's screen (dictation uses the microphone too).
    func muted() -> Bool? {
        if let known = current() { return known }
        // Dictation can be long: after a while, look less often.
        misses += 1
        guard misses <= 10 || misses % 5 == 0, scan() else { return nil }
        misses = 0
        return current()
    }

    // The button leaves when the call starts. While it stays the press was not heard: again, now with the focus on it.
    func dial() -> Bool {
        var pressed = false
        let limit = Date().addingTimeInterval(8)
        while Date() < limit {
            if let b = find([CallButtons.talk])[0] {
                if pressed { AXUIElementSetAttributeValue(b, kAXFocusedAttribute as CFString, kCFBooleanTrue) }
                pressed = push(b) || pressed
                for _ in 0..<8 {
                    Thread.sleep(forTimeInterval: 0.1)
                    if pressed, find([CallButtons.talk])[0] == nil { return true }
                }
            } else if pressed { return true } else { Thread.sleep(forTimeInterval: 0.3) }
        }
        return false
    }

    // Claude lists a button before it can be pressed, and until then answers that a press worked without doing it.
    private func push(_ b: AXUIElement) -> Bool {
        for _ in 0..<30 {
            var actions: CFArray?
            AXUIElementCopyActionNames(b, &actions)
            if (actions as? [String])?.contains(kAXPressAction) == true { return AXUIElementPerformAction(b, kAXPressAction as CFString) == .success }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }

    func press(end: Bool, muted: Bool) -> Bool {
        // A call just asked for may still be on its way.
        if end { for _ in 0..<20 where self.muted() == nil { Thread.sleep(forTimeInterval: 0.3) } }
        // A button that says the opposite was already pressed in Claude.
        if let now = self.muted(), !end, now != muted { return true }
        guard let b = end ? endButton : micButton else { return false }
        return push(b)
    }

    func forget() { endButton = nil; micButton = nil; misses = 0 }

    var prepared: Bool { turnedOn && kill(pid, 0) == 0 }

    // Claude takes 2 s to make its buttons ready to be pressed: it is asked before the tap.
    @discardableResult func prepare() -> AXUIElement? {
        guard let app = CallButtons.app() else { return nil }
        if app.processIdentifier != pid { root = nil; turnedOn = false }
        if root == nil {
            pid = app.processIdentifier
            root = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(root!, 1)
        }
        // Electron describes its window only when asked. It goes back when it is not needed.
        // Asked once: it always reads as off, and asking again starts the 2 s over.
        if !turnedOn { turnedOn = AXUIElementSetAttributeValue(root!, "AXManualAccessibility" as CFString, kCFBooleanTrue) == .success }
        return root
    }

    func leave() {
        if turnedOn, let root { AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanFalse) }
        turnedOn = false
        root = nil
    }

    // The buttons found before, while they are still there.
    private func current() -> Bool? {
        guard let e = endButton, let m = micButton, CallButtons.end.contains(name(e)) else { return nil }
        let n = name(m)
        return CallButtons.unmute.contains(n) ? true : CallButtons.mute.contains(n) ? false : nil
    }

    private func scan() -> Bool {
        let found = find([CallButtons.end, CallButtons.mute.union(CallButtons.unmute)])
        endButton = found[0]; micButton = found[1]
        return endButton != nil && micButton != nil
    }

    // The first button with a name of each set.
    private func find(_ wanted: [Set<String>]) -> [AXUIElement?] {
        var found = [AXUIElement?](repeating: nil, count: wanted.count)
        guard let root = root ?? prepare() else { return found }
        var list = attribute(root, kAXWindowsAttribute) as? [AXUIElement] ?? []
        // A full-screen window on another Space is missing from the list, but it is still the main one.
        if let main = attribute(root, kAXMainWindowAttribute), CFGetTypeID(main) == AXUIElementGetTypeID() { list.append(main as! AXUIElement) }
        var i = 0
        while i < list.count, i < 20_000, found.contains(where: { $0 == nil }) {
            let e = list[i]
            i += 1
            if attribute(e, kAXRoleAttribute) as? String == kAXButtonRole {
                let n = name(e)
                for (k, names) in wanted.enumerated() where found[k] == nil && names.contains(n) { found[k] = e }
            } else if let c = attribute(e, kAXChildrenAttribute) as? [AXUIElement] { list += c }
        }
        return found
    }

    private func name(_ e: AXUIElement) -> String {
        for k in [kAXTitleAttribute, kAXDescriptionAttribute] { if let s = attribute(e, k) as? String, !s.isEmpty { return s } }
        return ""
    }

    private func attribute(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }
}

// The mark of a call in the conversations of Claude Code. The words said are not kept.
enum CallMark {
    static func found(since: Date) -> Bool {
        let fm = FileManager.default
        let projects = fm.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
        let folders = (try? fm.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? []
        for file in folders.flatMap({ (try? fm.contentsOfDirectory(at: $0, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] }) where file.pathExtension == "jsonl" {
            guard let at = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate, at >= since,
                  let h = try? FileHandle(forReadingFrom: file) else { continue }
            defer { try? h.close() }
            let size = (try? h.seekToEnd()) ?? 0
            try? h.seek(toOffset: size > 1 << 18 ? size - 1 << 18 : 0)
            if let d = try? h.readToEnd(), isIn(String(decoding: d, as: UTF8.self), since: since) { return true }
        }
        return false
    }

    static func isIn(_ lines: String, since: Date) -> Bool {
        lines.split(separator: "\n").contains { line in
            // The name alone can be in any message.
            guard line.contains("voice_call_talk"), let o = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  o["type"] as? String == "system", o["subtype"] as? String == "voice_call_talk",
                  let at = (o["timestamp"] as? String).flatMap(QuotaLogic.date) else { return false }
            return at >= since
        }
    }
}
