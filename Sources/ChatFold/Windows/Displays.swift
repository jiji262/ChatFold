import AppKit

extension DockLayout {
    @MainActor static var screenTop: CGFloat { NSScreen.screens.first?.frame.maxY ?? 0 }

    @MainActor static func desktop(compact: Bool) -> DockLayout {
        let top = screenTop
        let areas = NSScreen.screens.map { $0.visibleFrame.flipped(at: top) }
        return DockLayout(areas: areas, compact: compact)
    }
}
