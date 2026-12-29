import AppKit

// Hidden shortcut: hold the left and the right side of our bar together.
final class Chord: NSObject, NSGestureRecognizerDelegate {
    static let shared = Chord()
    var onChord: () -> Void = {}
    private(set) var active = false   // taps and long presses are ignored meanwhile
    private var held: Set<String> = []
    private var recognizers: [String: NSPressGestureRecognizer] = [:]

    func attach(to view: NSView, side: String) {
        let g = NSPressGestureRecognizer(target: self, action: #selector(press(_:)))
        g.allowedTouchTypes = .direct
        g.minimumPressDuration = 0.5
        g.delegate = self
        view.addGestureRecognizer(g)
        recognizers[side] = g
        held.remove(side)   // the release of a hold on the previous bar never arrives
    }
    // The longer holds of the same place must still arrive; a tap must not.
    func gestureRecognizer(_ g: NSGestureRecognizer, shouldRecognizeSimultaneouslyWith other: NSGestureRecognizer) -> Bool { other is NSPressGestureRecognizer }
    func enable(_ side: String, _ on: Bool) { recognizers[side]?.isEnabled = on }

    @objc private func press(_ g: NSPressGestureRecognizer) {
        guard let side = recognizers.first(where: { $0.value === g })?.key else { return }
        switch g.state {
        case .began:
            held.insert(side)
            log("chord: \(side) held")
            guard held.count == 2, !active else { return }
            active = true
            onChord()
            // The bar is rebuilt, so the release may never arrive.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.held = []; self.active = false }
        case .ended, .cancelled, .failed:
            held.remove(side)
        default:
            break
        }
    }
}
