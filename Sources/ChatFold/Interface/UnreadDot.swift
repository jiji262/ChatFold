import AppKit

// 保留原生模板图标的深浅色适配，红点不拦截菜单栏点击。
final class UnreadDot: NSView {
    private static let diameter: CGFloat = 7
    private static let offset: CGFloat = 6
    private static let outline: CGFloat = 0.65

    init(on button: NSStatusBarButton) {
        super.init(frame: .zero)
        isHidden = true
        setAccessibilityElement(false)
        translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(self)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.diameter),
            heightAnchor.constraint(equalToConstant: Self.diameter),
            centerXAnchor.constraint(equalTo: button.centerXAnchor, constant: Self.offset),
            centerYAnchor.constraint(equalTo: button.centerYAnchor, constant: -Self.offset)
        ])
    }

    required init?(coder: NSCoder) { fatalError("仅以代码创建菜单栏红点") }

    func update(_ label: String?) {
        isHidden = label == nil
        guard let button = superview as? NSStatusBarButton else { return }
        let title = label.map { "叠语 · 未读 \($0)" } ?? "叠语"
        button.setAccessibilityLabel(title)
        button.toolTip = title + " · 点按显示或隐藏，右键打开菜单"
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        NSBezierPath(ovalIn: bounds).fill()
        NSColor.systemRed.setFill()
        NSBezierPath(ovalIn: bounds.insetBy(dx: Self.outline, dy: Self.outline)).fill()
    }
}
