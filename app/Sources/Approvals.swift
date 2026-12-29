import AppKit
import SwiftUI

// The shape of every button on the bar.
func squircle(_ r: NSRect) -> CGPath {
    RoundedRectangle(cornerRadius: 12, style: .continuous).path(in: r.insetBy(dx: 0.5, dy: 0.5)).cgPath
}

func squircleImage(fill: NSColor = .black, stroke: NSColor? = NSColor(white: 1, alpha: 0.38), draw: @escaping (NSRect) -> Void) -> NSImage {
    NSImage(size: NSSize(width: 56, height: 28), flipped: false) { r in
        guard let g = NSGraphicsContext.current?.cgContext else { return false }
        g.addPath(squircle(r))
        g.setFillColor(fill.cgColor)
        g.setStrokeColor((stroke ?? .clear).cgColor)
        g.setLineWidth(1)
        g.drawPath(using: stroke == nil ? .fill : .fillStroke)
        draw(r)
        return true
    }
}

// The look of a press.
func showPress(_ b: NSView) {
    b.wantsLayer = true
    let a = CAKeyframeAnimation(keyPath: "opacity")
    a.values = [1, 0.6, 0.6, 1]
    a.keyTimes = [0, 0.3, 0.6, 1]
    a.duration = 0.45
    b.layer?.add(a, forKey: "press")
}

func squircleButton(_ image: NSImage, label: String, target: AnyObject, action: Selector) -> NSButton {
    let b = NSButton(image: image, target: target, action: action)
    b.isBordered = false
    // The Touch Bar adds room at the sides of a button; without it the buttons keep the stack's own spacing.
    b.imageScaling = .scaleNone
    b.widthAnchor.constraint(equalToConstant: image.size.width).isActive = true
    b.setAccessibilityLabel(label)
    return b
}

// Permission requests from Claude Code and Codex, received on a local socket from scripts/approve-hook.mjs.
// The answer only ever travels from the app (a tap) back to the hook that asked.
final class Approvals {
    private struct Pending { let id: Int; let fd: Int32; let session: String; let provider: String; let tool: String; let call: String; let source: DispatchSourceRead }
    private var pending: [Pending] = []
    private var listener: DispatchSourceRead?
    private var shownAt = Date.distantPast
    private var nextId = 0
    private var shownId: Int?
    var onChange: () -> Void = {}
    var onEvent: (_ msg: [String: String]) -> Void = { _ in }
    var waiting: Bool { !pending.isEmpty }
    // Changes when another request reaches the front or the count changes, so the buttons are drawn again.
    var key: String? { pending.first.map { "\($0.id)/\(pending.count)" } }
    var provider: String? { pending.first?.provider }

    func start() {
        let path = Paths.support.appendingPathComponent("approve.sock").path
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { close(fd); return }
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: bytes) }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, size) } }
        guard bound == 0, chmod(path, 0o600) == 0, listen(fd, 8) == 0 else { close(fd); log("approvals: socket failed"); return }
        let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        src.setEventHandler { [weak self] in self?.accept(on: fd) }
        src.resume()
        listener = src
    }

    private func accept(on server: Int32) {
        let fd = Darwin.accept(server, nil, nil)
        guard fd >= 0 else { return }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        src.setEventHandler { [weak self] in self?.receive(fd, src) }
        src.setCancelHandler { close(fd) }
        src.resume()
    }

    private func receive(_ fd: Int32, _ src: DispatchSourceRead) {
        var buf = [UInt8](repeating: 0, count: 4096)
        let n = read(fd, &buf, buf.count)
        guard n > 0, let msg = try? JSONSerialization.jsonObject(with: Data(buf[0..<n])) as? [String: String] else {
            drop(fd); src.cancel(); return   // the hook went away
        }
        let session = msg["session"] ?? ""
        if msg["type"] == "ask" {
            nextId += 1
            pending.append(Pending(id: nextId, fd: fd, session: session, provider: msg["provider"] ?? "claude",
                                   tool: msg["tool"] ?? "", call: msg["call"] ?? "", source: src))
            changed()
        } else {
            let event = msg["event"] ?? ""
            onEvent(msg)
            src.cancel()
            // A finished tool settles only its own request (answered on screen): others may run next to it.
            // The start of a tool, or a subagent's end, says nothing about a pending request.
            let settled: (Pending) -> Bool
            switch event {
            case "PostToolUse", "PostToolUseFailure": settled = { $0.session == session && $0.call == msg["call"] }
            case "Stop", "StopFailure", "Interrupt", "SessionEnd", "UserPromptSubmit": settled = { $0.session == session }
            default: return
            }
            let old = pending.filter(settled)
            pending.removeAll(where: settled)
            old.forEach { $0.source.cancel() }
            if !old.isEmpty { changed() }
        }
    }

    // Every new request at the front starts the pause again, so a tap meant for the previous one is ignored.
    private func changed() {
        if shownId != pending.first?.id { shownId = pending.first?.id; shownAt = Date() }
        onChange()
    }

    private func drop(_ fd: Int32) {
        guard pending.contains(where: { $0.fd == fd }) else { return }
        pending.removeAll { $0.fd == fd }
        changed()
    }

    private func answer(_ behavior: String) {
        // Ignore a tap that lands just as the buttons appear.
        guard let p = pending.first, Date().timeIntervalSince(shownAt) > 0.7 else { return }
        let reply = Array("\(behavior) \(L("Denied on the Touch Bar."))\n".utf8)
        _ = write(p.fd, reply, reply.count)
        pending.removeFirst()
        p.source.cancel()
        changed()
    }

    // The demo presses ✓ by itself. Only for its own made-up requests, never for a real one.
    func pressDemo(in views: [NSView]) {
        guard let p = pending.first, p.session.hasPrefix("demo") else { return }
        for v in views {
            guard let b = (v as? NSStackView)?.arrangedSubviews.first(where: { $0 is NSButton }) else { continue }
            showPress(b)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, self.pending.first?.id == p.id else { return }
            self.shownAt = .distantPast
            self.answer("allow")
        }
    }

    @objc private func allow() { answer("allow") }
    @objc private func deny() { answer("deny") }

    func makeView() -> NSView {
        let label = NSTextField(labelWithString: L(Activity.action(tool: pending.first?.tool ?? "")))
        label.font = tileFont
        label.textColor = .white
        let stack = NSStackView(views: [label, button(check: true, #selector(allow)), button(check: false, #selector(deny))])
        stack.spacing = 8
        stack.setCustomSpacing(12, after: label)
        if let n = countText(pending.count) {
            let count = NSTextField(labelWithString: n)
            count.font = uiFont(10)
            count.textColor = timeGray
            stack.addArrangedSubview(count)
        }
        return stack
    }

    // Approve is filled and light, deny is an outline like the open buttons.
    private func button(check: Bool, _ action: Selector) -> NSButton {
        let image = check ? squircleImage(fill: NSColor(white: 0.9, alpha: 1), stroke: nil, draw: mark(true)) : squircleImage(draw: mark(false))
        return squircleButton(image, label: L(check ? "Approve" : "Deny"), target: self, action: action)
    }

    private func mark(_ check: Bool) -> (NSRect) -> Void {
        { r in
            (check ? NSColor.black : NSColor(white: 1, alpha: 0.9)).setStroke()
            let mark = NSBezierPath(); mark.lineWidth = check ? 1.8 : 1.6; mark.lineCapStyle = .round; mark.lineJoinStyle = .round
            let c = NSPoint(x: r.midX, y: r.midY)
            if check {
                mark.move(to: NSPoint(x: c.x - 5.5, y: c.y)); mark.line(to: NSPoint(x: c.x - 1.7, y: c.y - 3.8)); mark.line(to: NSPoint(x: c.x + 5.5, y: c.y + 3.8))
            } else {
                mark.move(to: NSPoint(x: c.x - 3.8, y: c.y - 3.8)); mark.line(to: NSPoint(x: c.x + 3.8, y: c.y + 3.8))
                mark.move(to: NSPoint(x: c.x - 3.8, y: c.y + 3.8)); mark.line(to: NSPoint(x: c.x + 3.8, y: c.y - 3.8))
            }
            mark.stroke()
        }
    }
}
