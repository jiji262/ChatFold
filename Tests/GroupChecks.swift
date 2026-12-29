import Foundation
import CoreGraphics
#if !STANDALONE
@testable import ChatFold
#endif

extension Suite {
    func automaticPlacement() async {
        let a = FixtureWindow(instance("WeChat", 15), firstState)
        let b = FixtureWindow(instance("QQ", 16), WindowState(frame: secondState.frame))
        let group = WindowGroup()
        group.minimizePrevious = true
        var layout = display
        layout.railOrigin = CGPoint(x: 100, y: 80)
        let foreground = try? await group.select(a, in: layout, intent: .foreground)
        expect(foreground?.client == CGRect(x: 344, y: 80, width: 900, height: 600), "首次从面板右侧吸附")
        _ = try? await group.select(b, in: layout, intent: .background)
        expect(group.members.count == 2 && group.active == a.owner && b.state == a.state,
               "后台窗口共用显示区，不改变选中项")
        expect(a.raisedFrames.isEmpty && b.raisedFrames.isEmpty, "自动吸附不发送激活命令")
        _ = try? await group.select(b, in: layout, intent: .foreground)
        expect(group.active == b.owner && a.state?.minimized == true, "外部激活切换账号并遵循最小化偏好")
        expect(await group.restoreAll(in: layout) == 0 && a.state == firstState, "静默接管时也保留原始坐标")
        b.state = secondState
        _ = try? await group.select(b, in: layout, intent: .background)
        expect(group.members.isEmpty && b.state == secondState, "不自动展开最小化窗口")
        let attaching = Task { try? await group.select(a, in: layout, intent: .foreground) }
        let deadline = ContinuousClock.now + .seconds(1)
        while !group.busy && ContinuousClock.now < deadline { await Task.yield() }
        expect(group.busy, "确实在调整位置的过程中最小化")
        a.state?.minimized = true
        _ = await attaching.value
        expect(a.state?.minimized == true && group.active == nil, "吸附过程中用户最小化，不能自动展开")
    }

    var display: DockLayout {
        DockLayout(areas: [CGRect(x: 0, y: 20, width: 1440, height: 870)], compact: false)
    }

    var firstState: WindowState {
        WindowState(frame: CGRect(x: 50, y: 25, width: 900, height: 600))
    }

    var secondState: WindowState {
        WindowState(frame: CGRect(x: 300, y: 80, width: 640, height: 560), minimized: true)
    }

    func switching() async {
        let a = FixtureWindow(instance("WeChat", 11), firstState)
        let b = FixtureWindow(instance("QQ", 17), secondState)
        let group = WindowGroup()
        group.minimizePrevious = true
        let docked = try? await group.select(a, in: display)
        expect(docked?.client.minX == 244, "首次接入为侧栏腾出空间")
        let next = try? await group.select(b, in: display)
        expect(group.active == b.owner && next == docked, "切换同一个显示区")
        expect(a.state?.minimized == true && b.state?.minimized == false, "按偏好最小化上个已接入窗口")
        _ = try? await group.select(a, in: display)
        expect(a.state?.minimized == false, "再次切换恢复窗口")
        expect(await group.restoreAll(in: display) == 0 && group.active == nil, "退出清空管理状态")
        expect(a.state == firstState, "多次切换仍恢复首次接入的坐标")
        expect(b.state == secondState, "恢复原始大小和最小化状态")
    }
}

extension Suite {
    func fallback() async {
        let a = FixtureWindow(instance("WeChat", 91), firstState)
        let b = FixtureWindow(instance("QQ", 4), secondState)
        let group = WindowGroup()
        group.minimizePrevious = true
        _ = try? await group.select(a, in: display)
        b.acceptsFocus = false
        expect((try? await group.select(b, in: display)) == nil, "目标拒绝置前时报告失败")
        expect(group.active == a.owner && a.state?.minimized == false, "失败保留前一个可见窗口")
        expect(b.state == secondState && !group.members.contains(b.owner), "失败还原目标并解除新增绑定")
        b.acceptsFocus = true
        b.canMove = false
        _ = try? await group.select(b, in: display)
        expect(b.state == secondState, "移动失败也要恢复原有最小化状态")
        b.canMove = true
        _ = try? await group.select(b, in: display)
        b.state?.fullScreen = true
        let count = b.attempts
        expect(!(await group.release(b.owner, in: display)), "全屏中的窗口等待退出后重试")
        expect(b.attempts == count, "不改全屏窗口")
        b.state?.fullScreen = false
        b.canMove = false
        expect(await group.restoreAll(in: display) == 1, "恢复失败的窗口保留原始快照")
        b.canMove = true
        expect(await group.restoreAll(in: display) == 0 && b.state == secondState, "再次恢复仍有最初坐标")
        a.closed = true
        let old = a.attempts
        _ = try? await group.select(a, in: display)
        expect(old == a.attempts && group.active == nil, "失效窗口不接收操作")
    }

    func follow() async {
        let a = FixtureWindow(instance("WeChat", 41), firstState)
        let group = WindowGroup()
        _ = try? await group.select(a, in: display)
        let userFrame = CGRect(x: 336, y: 120, width: 720, height: 570)
        a.state?.frame = userFrame
        let current = group.follow(in: display)
        expect(current?.rail.origin == CGPoint(x: 92, y: 120), "聊天窗口移动后侧栏跟随")
        expect(group.slot == userFrame, "更新下一次切换位置与尺寸")
        _ = group.drag(to: CGPoint(x: 160, y: 160), in: display)
        expect(a.state?.frame.origin == CGPoint(x: 404, y: 160), "移动侧栏反向带动客户区")
        a.state?.minimized = true
        let count = a.attempts
        expect(group.follow(in: display) == nil && a.attempts == count, "后台轮询不会唤醒最小化窗口")
        a.closed = true
        group.forgetClosed()
        expect(group.members.isEmpty && group.active == nil && group.slot == nil, "关闭后清除旧绑定")
    }
}

extension Suite {
    func responsiveSwitching() async {
        let group = WindowGroup()
        let a = FixtureWindow(instance("QQ", 10), firstState)
        let b = FixtureWindow(instance("WeChat", 11), firstState)
        let expected = display.pair(for: firstState.frame)!.client
        let first = Task { try await group.select(a, in: display) }
        let limit = ContinuousClock.now + .seconds(1)
        while a.attempts == 0 && ContinuousClock.now < limit { await Task.yield() }
        expect(a.raisedFrames == [expected] && group.busy && group.active == nil,
               "目标收到正确坐标后即置前，稳定性检查完成前不提交选中状态")
        _ = try? await first.value
        expect(a.raisedFrames.count == 1, "确认最终位置不重复抢焦点")
        b.state?.frame = expected
        _ = try? await group.select(b, in: display)
        let reads = b.closedReads
        let writes = a.attempts
        _ = try? await group.select(a, in: display)
        expect(b.closedReads == reads && a.attempts == writes, "已贴合切换不探测其他应用也不重写坐标")
        expect(group.active == a.owner && a.raisedFrames.count == 2, "再次点选直接置前")
        expect(a.stateReads == a.readsAtRaise, "已对齐的窗口置前后不再同步查坐标阻塞点击")
    }

    func mixedGeometry() async {
        let group = WindowGroup()
        let desktop = DockLayout(areas: [CGRect(x: 48, y: 33, width: 1464, height: 949)], compact: false)
        let source = WindowState(frame: CGRect(x: 292, y: 262, width: 960, height: 640))
        let other = WindowState(frame: CGRect(x: 304, y: 143, width: 942, height: 713))
        let a = FixtureWindow(instance("QQ", 11), source)
        let b = FixtureWindow(instance("QQ", 12), other)
        b.separatesResize = true
        _ = try? await group.select(a, in: desktop)
        let next = try? await group.select(b, in: desktop)
        expect(next?.client == source.frame && b.state == source, "不同尺寸的 QQ 切换后必须同时对齐位置和尺寸")
        expect(group.active == b.owner && group.unconfirmed.isEmpty, "完整到位后才更新选中状态")
        let count = await group.restoreAll(in: desktop)
        expect(count == 0 && a.state == source && b.state == other, "分步缩放和移动的客户端退出后精确还原")
    }

    func screenLimit() async {
        let group = WindowGroup()
        let desktop = DockLayout(areas: [CGRect(x: 48, y: 33, width: 1464, height: 949)], compact: false)
        let top = WindowState(frame: CGRect(x: 292, y: 56, width: 920, height: 840))
        let bottom = WindowState(frame: CGRect(x: 201, y: 262, width: 960, height: 640))
        let a = FixtureWindow(instance("WeChat", 21), top)
        let b = FixtureWindow(instance("QQ", 22), bottom)
        b.screenBottom = 982
        _ = try? await group.select(a, in: desktop)
        _ = try? await group.select(b, in: desktop)
        expect(b.state == top && !b.clipped, "从屏幕底部切换到更高的窗口时避免中途越界")
        let count = await group.restoreAll(in: desktop)
        expect(count == 0 && b.state == bottom && !b.clipped, "一次退出即可还原且不触发系统裁切")
    }

    func transientSuccess() async {
        let group = WindowGroup()
        let w = FixtureWindow(instance("WeChat", 27), firstState)
        w.rebound = .milliseconds(105)
        let result = try? await group.select(w, in: display)
        try? await Task.sleep(for: .milliseconds(140))
        expect(result?.client.minX == 244 && w.state?.frame == result?.client, "首次读回成功后回弹的窗口须重新对齐")
    }

    func slowAnimation() async {
        let group = WindowGroup()
        let w = FixtureWindow(instance("QQ", 23), firstState)
        w.repeatedDelay = .milliseconds(420)
        let result = try? await group.select(w, in: display)
        expect(result?.client.minX == 244 && w.state?.frame == result?.client, "不反复打断尚在执行的移动动画")
        let failures = await group.restoreAll(in: display)
        try? await Task.sleep(for: .milliseconds(460))
        expect(failures == 0 && w.state == firstState, "慢动画结束后没有延迟到达的坐标写入")
    }

    func roundedFrame() async {
        let group = WindowGroup()
        let fractional = WindowState(frame: CGRect(x: 292.5, y: 40, width: 800, height: 600))
        let integral = WindowState(frame: CGRect(x: 320, y: 40, width: 800, height: 600))
        let a = FixtureWindow(instance("WeChat", 33), fractional)
        let b = FixtureWindow(instance("QQ", 34), integral)
        b.wholePoints = true
        _ = try? await group.select(a, in: display)
        let next = try? await group.select(b, in: display)
        expect(next?.client.minX == 293 && group.active == b.owner, "允许客户端将半点坐标取整")
        expect(next?.rail.maxX == 285 && next?.client == b.state?.frame, "按最终读回的坐标贴合侧栏")
        let failures = await group.restoreAll(in: display)
        expect(failures == 0 && b.state == integral, "取整不影响原位还原")
    }

    func resumeShift() async {
        let group = WindowGroup()
        let resting = WindowState(frame: secondState.frame)
        let a = FixtureWindow(instance("WeChat", 15), resting)
        let b = FixtureWindow(instance("QQ", 16), secondState)
        b.resumingFrame = firstState.frame
        _ = try? await group.select(a, in: display)
        let next = try? await group.select(b, in: display)
        expect(next?.client == resting.frame && b.state == resting, "取消最小化后根据新坐标重新贴合")
        let failures = await group.restoreAll(in: display)
        expect(failures == 0 && b.state == secondState, "恢复最小化前的初始尺寸和位置")
        _ = try? await group.select(a, in: display)
        a.resumingFrame = firstState.frame
        a.state?.minimized = true
        let pending = await group.restoreAll(in: display)
        expect(pending == 0 && a.state == resting, "退出时取消最小化也要等窗口回到原位")
    }

    func onePointDrift() async {
        let group = WindowGroup()
        let desktop = DockLayout(areas: [CGRect(x: 48, y: 33, width: 1464, height: 949)], compact: false)
        let goal = WindowState(frame: CGRect(x: 292, y: 262, width: 960, height: 640))
        let other = WindowState(frame: CGRect(x: 225, y: 56, width: 920, height: 840))
        let a = FixtureWindow(instance("QQ", 12), goal)
        let b = FixtureWindow(instance("WeChat", 18), other)
        let offset = CGRect(x: 292, y: 261, width: 960, height: 641)
        var clipped = false
        b.constrain = { frame in
            if frame == goal.frame { clipped = true }
            guard clipped else { return frame }
            // 缩放被限高时重设高度无效，移动到目标坐标后窗口才恢复正确高度。
            return frame.origin == goal.frame.origin && frame.size == offset.size ? goal.frame : offset
        }
        _ = try? await group.select(a, in: desktop)
        let result = try? await group.select(b, in: desktop)
        expect(result?.client == goal.frame && b.state == goal, "纠偏时位置和高度各差一点仍需换序验证")
    }

    func delayedWindow() async {
        let group = WindowGroup()
        let window = FixtureWindow(instance("QQ", 7), firstState)
        window.delay = .milliseconds(90)
        let result = try? await group.select(window, in: display)
        try? await Task.sleep(for: .milliseconds(130))
        expect(result?.client.minX == 244 && group.active == window.owner, "延迟生效的移动需等待读回再置前")
        expect(window.raisedFrames == [result?.client].compactMap { $0 }, "写入时坐标尚未生效，不能提前置前")
        expect(group.members.contains(window.owner), "异步移动保留最早的快照")
        let opened = window.state
        window.state = nil
        let failed = await group.restoreAll(in: display)
        expect(failed == 1, "状态暂缺时不提前删除还原快照")
        window.state = opened
        window.delay = .milliseconds(80)
        let restored = await group.restoreAll(in: display)
        expect(restored == 0 && window.state == firstState, "异步还原也需要确认后再释放")
        window.canMove = false
        _ = try? await group.select(window, in: display)
        expect(group.members.contains(window.owner), "坐标未能确认时继续保留快照")
        window.canMove = true
        window.state?.frame.origin.x = 560
        _ = await group.restoreAll(in: display)
        expect(window.state == firstState, "延迟抵达的更改可在退出时恢复")
    }
}
