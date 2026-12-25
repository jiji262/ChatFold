import AppKit
import SwiftUI

// 只有顶端的拖动区接管鼠标，账号按钮不会触发窗口移动。
struct DragGrip: NSViewRepresentable {
    func makeNSView(context: Context) -> GripView { GripView() }
    func updateNSView(_ nsView: GripView, context: Context) {}

    final class GripView: NSView {
        private var start: CGPoint?
        private var origin: CGPoint?
        private var dragging = false

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

        override func mouseDown(with event: NSEvent) {
            dragging = false
            start = NSEvent.mouseLocation
            origin = window?.frame.origin
        }

        override func mouseDragged(with event: NSEvent) {
            guard let start, let origin else { return }
            dragging = true
            let point = NSEvent.mouseLocation
            let destination = CGPoint(x: origin.x + point.x - start.x, y: origin.y + point.y - start.y)
            if let rail = window as? RailPanel { rail.userMoved?(destination, false) }
        }

        override func mouseUp(with event: NSEvent) {
            defer { start = nil; origin = nil; dragging = false }
            guard dragging, let rail = window as? RailPanel else { return }
            rail.userMoved?(rail.frame.origin, true)
        }
    }
}

final class RailPanel: NSPanel {
    var userMoved: ((CGPoint, Bool) -> Void)?
    var userClosed: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func performClose(_ sender: Any?) { userClosed?() }
}
