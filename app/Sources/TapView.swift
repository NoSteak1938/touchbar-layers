import AppKit

// Item wrapper: short and long press.
final class TapView: NSView {
    private let onTap: (() -> Void)?
    private let onLong: (() -> Void)?
    var takesTap: (NSGestureRecognizer) -> Bool = { _ in false }   // the content's own use for a tap

    init(content: NSView, onTap: (() -> Void)? = nil, onLong: (() -> Void)? = nil) {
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

    @objc func tap(_ g: NSGestureRecognizer) { if !takesTap(g) { onTap?() } }
    @objc func long(_ g: NSPressGestureRecognizer) { if g.state == .began { onLong?() } }
}
