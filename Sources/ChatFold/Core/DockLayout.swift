import CoreGraphics
import Foundation

struct Pair: Equatable {
    let rail: CGRect
    let client: CGRect
}

// 布局一律用 AX 全局坐标，原点在主屏左上角，单位为点。
struct DockLayout {
    static let wide: CGFloat = 236
    static let narrow: CGFloat = 72
    static let gap: CGFloat = 8
    static let minimum = CGSize(width: 420, height: 320)
    let areas: [CGRect]
    let compact: Bool
    var railOrigin: CGPoint?

    var width: CGFloat { compact ? Self.narrow : Self.wide }
    var offset: CGFloat { width + Self.gap }

    func placement(for frame: CGRect, slot: CGRect?) -> Pair? {
        let requested = slot ?? frame
        guard let railOrigin else { return pair(for: requested) }
        // 面板靠近屏幕右边时，按面板所在屏幕约束整组，避免聊天窗口跨到副屏。
        let anchor = CGRect(origin: railOrigin, size: CGSize(width: width, height: 1))
        let client = CGRect(origin: railOrigin, size: requested.size).offsetBy(dx: offset, dy: 0)
        return pair(for: client, anchor: anchor)
    }

    func pair(for requested: CGRect, anchor: CGRect? = nil) -> Pair? {
        guard requested.usable, let screen = bestArea(for: anchor ?? requested) else { return nil }
        let available = screen.divided(atDistance: offset, from: .minXEdge).remainder
        guard available.usable, available.width >= Self.minimum.width,
              available.height >= Self.minimum.height else { return nil }
        let frame = requested.fitted(in: available)
        return Pair(rail: rail(for: frame), client: frame)
    }

    func rail(for frame: CGRect) -> CGRect {
        CGRect(x: frame.minX - offset, y: frame.minY, width: width, height: frame.height)
    }

    func movingRail(to point: CGPoint, client: CGRect) -> Pair? {
        let origin = CGPoint(x: point.x + offset, y: point.y)
        return pair(for: CGRect(origin: origin, size: client.size))
    }

    func restore(_ original: CGRect) -> CGRect {
        guard let area = bestArea(for: original), original.usable else { return original }
        // 标题栏可能只在相交面积较小的屏幕上可达。
        let reachable = areas.contains { screen in
            let visible = original.intersection(screen)
            return visible.width >= Self.narrow && visible.minY == original.minY && visible.height >= Self.narrow
        }
        return reachable ? original : original.fitted(in: area)
    }

    func bestArea(for frame: CGRect) -> CGRect? {
        let valid = areas.filter(\.usable)
        return valid.max {
            $0.intersection(frame).surface < $1.intersection(frame).surface
        }
    }
}

extension CGRect {
    var usable: Bool {
        !isNull && !isInfinite && origin.x.isFinite && origin.y.isFinite &&
        size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0
    }

    fileprivate var surface: CGFloat { usable ? width * height : 0 }

    func approximately(_ other: CGRect) -> Bool {
        let tolerance: CGFloat = 1
        return abs(minX - other.minX) <= tolerance && abs(minY - other.minY) <= tolerance
            && abs(width - other.width) <= tolerance && abs(height - other.height) <= tolerance
    }

    func flipped(at top: CGFloat) -> CGRect {
        CGRect(x: minX, y: top - maxY, width: width, height: height)
    }

    func fitted(in bounds: CGRect) -> CGRect {
        let w = min(width, bounds.width)
        let h = min(height, bounds.height)
        let x = min(max(minX, bounds.minX), bounds.maxX - w)
        let y = min(max(minY, bounds.minY), bounds.maxY - h)
        return CGRect(x: x, y: y, width: w, height: h)
    }
}
