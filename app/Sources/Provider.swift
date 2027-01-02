// The two assistants: their apps, accent colors and icons.
import AppKit

struct Accent {
    let box: NSColor     // filled, with white text on it
    let text: NSColor    // on black
    let light: NSColor   // the band of light over the text
}

private func rgb(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}

enum Provider {
    static let all = ["claude", "codex"]
    // scripts/prototype.sh chatgpt: a made-up ChatGPT, for who does not have it.
    static let simulated = ProcessInfo.processInfo.environment["SIDEKICK_FAKE_CHATGPT"] != nil

    // Whose meter to show; nil for the two side by side, which is how they rest when both have limits (`pair`).
    // A tap (`byHand`) is kept during a task, but a request and a call need their own buttons.
    static func shown(asking: String?, call: Bool, busy: String?, byHand: Bool, pair: Bool, chosen: String?, resting: String) -> String? {
        if let asking { return asking }
        if call { return "claude" }
        if let busy, !(pair && byHand) { return busy }
        return pair ? chosen : resting
    }

    static func appIds(_ p: String) -> [String] {
        if p == "codex" { return ["com.openai.codex", "com.openai.chat"] }
        return [ProcessInfo.processInfo.environment["SIDEKICK_CLAUDE_ID"] ?? "com.anthropic.claudefordesktop"]
    }
    static func name(_ p: String) -> String { p == "codex" ? "ChatGPT" : "Claude" }
    static func download(_ p: String) -> URL { URL(string: p == "codex" ? "https://chatgpt.com/download" : "https://claude.ai/download")! }
    // Asking macOS is slow for something needed at every drawing, so the answer is kept: main.swift renews it when an app opens or closes.
    private static var open = running()
    private static func running() -> Set<String> {
        Set(all.filter { appIds($0).contains { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty } })
    }
    static func refreshOpen() { open = running() }
    static func isOpen(_ p: String) -> Bool { open.contains(p) || simulated && p == "codex" }

    // OpenAI's green is #10A37F; the box is a darker one, so white text on it has the same contrast as on Claude's orange.
    static func accent(_ p: String) -> Accent {
        p == "codex" ? Accent(box: rgb(0x0E8A6B), text: rgb(0x10A37F), light: rgb(0x7FE3C6))
                     : Accent(box: rgb(0xC15F3C), text: rgb(0xD97757), light: rgb(0xFFB08F))
    }
}

// Simplified one-color mark of the assistant in use, at the left of the meter.
final class ProviderIcon: NSView {
    private let provider: String
    init(_ provider: String) {
        self.provider = provider
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(Provider.name(provider))
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: 16, height: 16) }

    override func draw(_ dirtyRect: NSRect) { ProviderIcon.draw(provider, in: bounds) }

    static func draw(_ provider: String, in bounds: NSRect) {
        NSColor(white: 1, alpha: 0.85).setStroke()
        let path = NSBezierPath()
        path.lineCapStyle = .round
        if provider == "codex" {
            // Three links around the center.
            path.lineWidth = 1.2
            for i in 0..<3 {
                let link = NSBezierPath(roundedRect: NSRect(x: -7, y: -3.4, width: 14, height: 6.8), xRadius: 3.4, yRadius: 3.4)
                link.transform(using: AffineTransform(rotationByDegrees: CGFloat(i) * 60 + 30))
                path.append(link)
            }
        } else {
            // A burst of eleven rays of uneven length.
            path.lineWidth = 1.5
            for (i, r) in [7.2, 6.3, 7, 6.2, 7.2, 6.5, 7, 6.2, 7.2, 6.4, 6.9].enumerated() {
                let a = Double(i) * 2 * .pi / 11 + .pi / 2
                path.move(to: NSPoint(x: cos(a) * 1.4, y: sin(a) * 1.4))
                path.line(to: NSPoint(x: cos(a) * r, y: sin(a) * r))
            }
        }
        path.transform(using: AffineTransform(translationByX: bounds.midX, byY: bounds.midY))
        path.stroke()
    }
}
