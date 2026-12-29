import AppKit
import SwiftUI

@MainActor
final class PanelHost {
    static let welcomeSize = CGSize(width: 352, height: 424)
    static let initialHeight: CGFloat = 490
    private let desk: Desk
    private let monitor: WorkspaceMonitor
    private let panel: RailPanel
    private var wasWelcome: Bool?
    private var lastDrag = ContinuousClock.now
    private var visible: Bool { panel.isVisible }

    init(desk: Desk, monitor: WorkspaceMonitor) {
        self.desk = desk
        self.monitor = monitor
        let rect = CGRect(origin: .zero, size: Self.welcomeSize)
        panel = RailPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "叠语"
        applyPinning()
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        let content = NSHostingView(rootView: RailView(desk: desk))
        content.sizingOptions = []
        panel.contentView = content
        panel.userMoved = { [weak self] position, end in self?.moved(position, end: end) }
        panel.userClosed = { [weak self] in self?.close() }
        desk.layoutChanged = { [weak self] rect in self?.layout(rect) }
        desk.automatic.railOrigin = { [weak panel] in panel?.frame.flipped(at: DockLayout.screenTop).origin }
        monitor.bringRailForward = { [weak panel] in panel?.orderFrontRegardless() }
        layout(nil)
    }

    func togglePinning() {
        desk.change { $0.pinSidebar = !$0.sidebarPinned }
        applyPinning()
    }

    private func applyPinning() {
        let pinned = desk.preferences.sidebarPinned
        panel.isFloatingPanel = pinned
        panel.level = pinned ? .floating : .normal
        panel.collectionBehavior = pinned
            ? [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            : [.moveToActiveSpace, .ignoresCycle]
    }

    func show() {
        monitor.panelVisible = true
        monitor.align(constrain: false)
        panel.orderFrontRegardless()
        desk.resumeAfterClose()
    }

    func close() {
        guard visible else { return }
        monitor.panelClosed()
        panel.orderOut(nil)
        desk.closeAttachedWindows()
    }

    func hide() {
        monitor.panelVisible = false
        panel.orderOut(nil)
    }

    func toggle() {
        if visible && panel.isOnActiveSpace && panel.occlusionState.contains(.visible) { hide() }
        else { show() }
    }

    func layout(_ frame: CGRect?) {
        let top = DockLayout.screenTop
        let current = panel.frame.flipped(at: top)
        let desktop = desk.layout
        let area = desktop.bestArea(for: current) ?? current
        var next = frame ?? defaultFrame(current, area: area)
        if !monitor.railDragging { next = next.fitted(in: desktop.bestArea(for: next) ?? area) }
        wasWelcome = desk.needsWelcome
        guard current != next else { return }
        panel.setFrame(next.flipped(at: top), display: true)
        panel.invalidateShadow()
    }

    private func defaultFrame(_ current: CGRect, area: CGRect) -> CGRect {
        if desk.needsWelcome {
            let size = Self.welcomeSize
            return CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2,
                          width: size.width, height: size.height)
        }
        let width = desk.layout.width
        if wasWelcome == false {
            return CGRect(origin: current.origin, size: CGSize(width: width, height: current.height))
        }
        let origin = desk.preferences.position ?? CGPoint(x: area.minX + 26, y: area.minY + 58)
        return CGRect(origin: origin, size: CGSize(width: width, height: Self.initialHeight))
    }

    private func moved(_ origin: CGPoint, end: Bool) {
        monitor.railDragging = !end
        let next = CGRect(origin: origin, size: panel.frame.size).flipped(at: DockLayout.screenTop)
        guard end || ContinuousClock.now - lastDrag > .milliseconds(25) else {
            panel.setFrameOrigin(origin)
            return
        }
        lastDrag = ContinuousClock.now
        var position = next
        if desk.trusted, let pair = desk.group.drag(to: next.origin, in: desk.layout) {
            position = pair.rail
        } else if end, let bounds = desk.layout.bestArea(for: next) {
            position = next.fitted(in: bounds)
        }
        layout(position)
        if end && !desk.needsWelcome { desk.change { $0.position = position.origin } }
    }
}
