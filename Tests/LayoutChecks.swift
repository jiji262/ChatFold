import CoreGraphics
import Foundation
#if !STANDALONE
@testable import ChatFold
#endif

extension Suite {
    func layout() {
        let desktop = CGRect(x: 0, y: 25, width: 1440, height: 825)
        let offset = CGRect(x: 1440, y: 160, width: 1440, height: 825)
        let crossing = CGRect(x: 1250, y: 55, width: 1000, height: 630)
        let staggered = DockLayout(areas: [desktop, offset], compact: false)
        expect(staggered.restore(crossing) == crossing, "任意屏可触及标题栏时保留跨屏原位")
        let left = CGRect(x: -1280, y: -90, width: 1280, height: 960)
        let layout = DockLayout(areas: [desktop, left], compact: false)
        let frame = CGRect(x: 460, y: 85, width: 870, height: 680)
        guard let pair = layout.pair(for: frame) else { return expect(false, "有足够空间可并排放置") }
        expect(pair.client == frame, "有空间时保留聊天窗口原位置与尺寸")
        expect(pair.rail == CGRect(x: 216, y: 85, width: 236, height: 680), "侧栏高度对齐并保留 8 点间距")
        let large = CGRect(x: -1270, y: -150, width: 1230, height: 1100)
        let off = layout.pair(for: large)
        expect(off?.client == CGRect(x: -1036, y: -90, width: 1036, height: 960), "左侧副屏内为超大窗口留出侧栏")
        expect(off?.rail == CGRect(x: -1280, y: -90, width: 236, height: 960), "副屏负坐标")
        let compact = DockLayout(areas: [desktop], compact: true)
        expect(compact.pair(for: frame)?.rail.minX == 380, "收起时保持客户区位置")
        let dragged = compact.movingRail(to: CGPoint(x: 80, y: 62), client: frame)
        expect(dragged?.client.origin == CGPoint(x: 160, y: 62), "拖动侧栏带动窗口")
        var moved = compact
        moved.railOrigin = CGPoint(x: 105, y: 84)
        let resumed = moved.placement(for: large, slot: frame)
        expect(resumed?.client == CGRect(x: 185, y: 84, width: 870, height: 680),
               "解除选中窗口后移动面板，下次沿用显示区大小和新面板原点")
        var nearEdge = staggered
        nearEdge.railOrigin = CGPoint(x: 1200, y: 80)
        expect(nearEdge.placement(for: frame, slot: nil)?.client.maxX == desktop.maxX,
               "面板靠近屏幕边界时不跳到另一台显示器")
        expect(layout.restore(frame) == frame, "正常退出精确还原")
        expect(compact.restore(large) == CGRect(x: 0, y: 25, width: 1230, height: 825), "断开外接屏后还原到可见区域")
        expect(DockLayout(areas: [], compact: false).pair(for: frame) == nil, "无屏幕时停止操控")
        let tiny = DockLayout(areas: [CGRect(x: 0, y: 0, width: 400, height: 300)], compact: false)
        expect(tiny.pair(for: frame) == nil, "过小工作区不强行挤压窗口")
        expect(frame.flipped(at: 900) == CGRect(x: 460, y: 135, width: 870, height: 680), "AX 坐标转 AppKit 坐标")
        expect(large.flipped(at: 900).flipped(at: 900) == large, "多屏坐标双向转换")
    }
}
