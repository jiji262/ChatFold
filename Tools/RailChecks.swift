import AppKit

extension WindowChecks {
    static func reopenExisting() async throws {
        let front = NSWorkspace.shared.frontmostApplication
        let first = try start("reopen-floating")
        defer { stop(first) }
        let other = try start("reopen")
        defer { stop(other) }
        let unavailable = try start("missing")
        defer { stop(unavailable) }
        let a = try find(first, windowCount: 0)
        let b = try find(other, windowCount: 0)
        let c = try find(unavailable, windowCount: 0)
        defer {
            let active = NSWorkspace.shared.frontmostApplication?.processIdentifier
            if active == a.pid || active == b.pid { _ = front?.activate(options: []) }
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        let desk = Desk(storage: PreferencesFile(url: file))
        desk.syncInstances([a, b, c])
        desk.scanned([a: [], b: [], c: []])
        desk.select(b)
        try await eventually("关闭主窗口后点击指定进程，重新打开并贴合") {
            !desk.busy && desk.selected == b && WindowScan.choices(for: b).count == 1
        }
        try until("同路径的另一个进程保持关闭") { WindowScan.choices(for: a).isEmpty }
        desk.cycle(1)
        try await eventually("无法唯一找回窗口时不切错账号") {
            !desk.busy && desk.selected == b && desk.notice != nil && !desk.attached.contains(c)
        }
        desk.cycle(1)
        try await eventually("跳过失败账号后，快捷键能找回只剩辅助浮窗的主窗口") {
            !desk.busy && desk.selected == a && desk.attached == [a, b]
        }
        try await reopenClosedSelection(desk, a)
        try await closeTogether(desk, a, b)
        try await closeDuringSwitch(desk, a, b)
        guard await desk.restoreAll() == 0 else { throw CheckError.failed("未还原重新打开的窗口") }
    }

    static func closeDuringSwitch(_ desk: Desk, _ a: Instance, _ b: Instance) async throws {
        let monitor = WorkspaceMonitor(desk) { [a, b] }
        let host = PanelHost(desk: desk, monitor: monitor)
        defer { host.hide(); monitor.stop() }
        host.show()
        desk.select(b)
        try await eventually("从重开后的账号切换到另一账号") {
            !desk.busy && desk.selected == b && desk.attached == [a, b]
        }
        guard let window = desk.group.bound(a), let frame = window.state?.frame,
              await WindowPlacement(target: frame.insetBy(dx: 18, dy: 14), layout: desk.layout).apply(to: window)
        else { throw CheckError.failed("准备切换中关闭的不同尺寸窗口") }
        desk.select(a)
        try await eventually("目标窗口正在贴合") { desk.group.busy }
        desk.select(b)
        host.close()
        try await eventually("切换中关闭会清空排队请求并关闭整组") {
            !desk.busy && desk.requested == nil && desk.attached.isEmpty &&
                [a, b].allSatisfy { WindowScan.choices(for: $0).isEmpty && $0.liveApplication != nil }
        }
        try await repeatedShow(desk, host, b)
    }

    static func closeTogether(_ desk: Desk, _ a: Instance, _ b: Instance) async throws {
        let monitor = WorkspaceMonitor(desk) { [a, b] }
        let host = PanelHost(desk: desk, monitor: monitor)
        host.show()
        defer { host.hide(); monitor.stop() }
        guard let panel = NSApp.windows.compactMap({ $0 as? RailPanel }).first(where: \.isVisible)
        else { throw CheckError.failed("找不到待关闭的侧栏") }
        panel.performClose(nil)
        try await eventually("关闭侧栏同步关闭已贴合的两个主窗口，保留两个进程") {
            !panel.isVisible && !desk.busy && [a, b].allSatisfy {
                $0.liveApplication != nil && WindowScan.choices(for: $0).isEmpty
            }
        }
        host.show()
        try await eventually("重开侧栏只恢复上次使用的账号") {
            panel.isVisible && !desk.busy && desk.selected == a &&
                WindowScan.choices(for: a).count == 1 && WindowScan.choices(for: b).isEmpty
        }
        panel.performClose(nil)
        host.show()
        try await eventually("关窗后立即重开也能恢复原账号") {
            panel.isVisible && !desk.busy && desk.selected == a && desk.attached == [a] &&
                WindowScan.choices(for: a).count == 1 && WindowScan.choices(for: b).isEmpty
        }
        host.close()
        try await eventually("再次关闭后等待窗口全部退出界面") {
            !desk.busy && desk.attached.isEmpty && WindowScan.choices(for: a).isEmpty
        }
        host.show()
        host.close()
        host.show()
        try await eventually("重开请求尚未执行时连续关闭重开，不丢失上次选择") {
            panel.isVisible && !desk.busy && desk.selected == a && desk.attached == [a] &&
                WindowScan.choices(for: a).count == 1 && WindowScan.choices(for: b).isEmpty
        }
    }

    static func independentWindow() async throws {
        let child = try start("multiple")
        defer { stop(child) }
        let owner = try find(child, windowCount: 2)
        let choices = WindowScan.choices(for: owner)
        guard choices.count == 2 else { throw CheckError.failed("等待同进程两个窗口") }
        let other = ManagedWindow(owner, choices[1])
        let before = other.state
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        let desk = Desk(storage: PreferencesFile(url: file))
        let monitor = WorkspaceMonitor(desk) { [owner] }
        let host = PanelHost(desk: desk, monitor: monitor)
        defer { host.hide(); monitor.stop() }
        desk.syncInstances([owner])
        desk.scanned([owner: choices])
        host.show()
        desk.select(owner, specific: choices[0])
        try await eventually("同进程两扇窗口只贴合指定的一扇") {
            !desk.busy && desk.selected == owner && other.state == before
        }
        host.close()
        host.show()
        try await eventually("关闭再重开不会接管同一进程的独立窗口") {
            !desk.busy && desk.attached.isEmpty && desk.selected == nil &&
                WindowScan.choices(for: owner).count == 1 && !other.closed && other.state == before
        }
        desk.scanned([owner: WindowScan.choices(for: owner)])
        desk.select(owner)
        try await eventually("再次切回该账号也不会把独立窗口当作主窗口") {
            !desk.busy && desk.attached.isEmpty && !other.closed && other.state == before
        }
        host.close()
        try await eventually("再次关闭后独立窗口仍在原位") {
            !desk.busy && !other.closed && other.state == before
        }
    }

    static func reopenClosedSelection(_ desk: Desk, _ owner: Instance) async throws {
        let choices = WindowScan.choices(for: owner)
        desk.scanned([owner: choices])
        guard let window = choices.first?.element, let close = window.read(kAXCloseButtonAttribute),
              CFGetTypeID(close) == AXUIElementGetTypeID(),
              AXUIElementPerformAction(close as! AXUIElement, kAXPressAction as CFString) == .success
        else { throw CheckError.failed("关闭已贴合的测试主窗口") }
        try await eventually("客户端关闭窗口后进程仍在运行") {
            owner.liveApplication != nil && WindowScan.choices(for: owner).isEmpty
        }
        desk.select(owner)
        try await eventually("扫描缓存尚未更新时，点击重开同一账号并替换失效窗口") {
            guard !desk.busy, desk.selected == owner, let current = desk.group.bound(owner) else { return false }
            return !current.closed && current.state?.frame == desk.group.slot && WindowScan.choices(for: owner).count == 1
        }
    }

    static func eventually(_ description: String, _ check: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(4)
        while ContinuousClock.now < end {
            if check() { print("通过 · \(description)"); return }
            try await Task.sleep(for: .milliseconds(35))
        }
        throw CheckError.failed(description)
    }

    // 与正式程序共用扫描、事件、切换与侧栏，只向扫描器提供本次创建的两个进程。
    static func integratedRail(_ a: ManagedWindow, _ b: ManagedWindow) async throws {
        let settings = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        let (initialA, initialB) = (a.state, b.state)
        let front = NSWorkspace.shared.frontmostApplication
        let desk = Desk(storage: PreferencesFile(url: settings))
        let monitor = WorkspaceMonitor(desk) { [a.owner, b.owner] }
        let previous = NSApp.windows
        let host = PanelHost(desk: desk, monitor: monitor)
        try disableAutomaticDocking(desk, host)
        let panels = NSApp.windows.compactMap { $0 as? RailPanel }
        guard let panel = panels.first(where: { !previous.contains($0) }) else { throw CheckError.failed("找不到侧栏") }
        excludeFromInput(panel)
        defer {
            host.hide(); monitor.stop()
            try? FileManager.default.removeItem(at: settings)
            let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
            if pid == a.owner.pid || pid == b.owner.pid { _ = front?.activate(options: []) }
        }
        monitor.start()
        host.show()
        try await eventually("关闭自动吸附后等待点选，空闲时不轮询拖动") {
            desk.choices.count == 2 && desk.attached.isEmpty && !monitor.isTracking
                && a.state == initialA && b.state == initialB
        }
        desk.select(a.owner)
        try await eventually("选中第一个进程，窗口与真实侧栏对齐") {
            !desk.busy && desk.selected == a.owner && aligned(panel, a)
        }
        desk.cycle(1)
        try await eventually("按侧栏顺序切换，实际客户区重合") {
            !desk.busy && desk.selected == b.owner && aligned(panel, b) && a.state == b.state
        }
        try await stacking(panel, selected: b.owner, other: a.owner)
        try await rapidSelection(desk, a, b)
        try await hideDuringSelection(desk, host, panel)
        try await followRail(desk, panel, b)
        host.hide()
        try until("单独隐藏侧栏保留贴合关系并停止跟踪") {
            !panel.isVisible && !monitor.panelVisible && !monitor.isTracking && desk.attached.count == 2
        }
        host.show()
        try until("重开同一个侧栏仍对齐上次选中的窗口") {
            panel.isVisible && monitor.panelVisible && desk.selected == b.owner && aligned(panel, b)
        }
        host.hide()
        try until("隐藏即停止跟踪拖动") { !panel.isVisible && !monitor.isTracking }
        try await quitDuringSwitch(desk, a, b)
        let failures = await desk.restoreAll()
        try until("从侧栏还原两个进程的窗口") { failures == 0 && a.state == initialA && b.state == initialB }
    }

    private static func excludeFromInput(_ panel: RailPanel) {
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
    }

    static func quitDuringSwitch(_ desk: Desk, _ target: ManagedWindow, _ current: ManagedWindow) async throws {
        guard let frame = target.state?.frame else { throw CheckError.failed("未找到目标坐标") }
        let layout = WindowPlacement(target: frame.insetBy(dx: 21, dy: 17), layout: desk.layout)
        guard await layout.apply(to: target) else { throw CheckError.failed("准备两步贴合") }
        desk.group.minimizePrevious = true
        desk.select(target.owner)
        try await eventually("切换到不同尺寸的窗口时开始退出") {
            desk.group.busy && desk.selected == current.owner
        }
        desk.quitting = true
        try await eventually("退出中不再抢焦点或收起原窗口，保留还原信息") {
            !desk.busy && desk.selected == current.owner && desk.attached.count == 2 &&
                current.state?.minimized == false && target.owner.liveApplication?.isActive == false
        }
    }

    static func hideDuringSelection(_ desk: Desk, _ host: PanelHost, _ panel: RailPanel) async throws {
        guard let current = desk.selected, let other = desk.attached.first(where: { $0 != current })
        else { throw CheckError.failed("需要两个已贴合窗口") }
        desk.select(other)
        desk.select(current)
        host.hide()
        try await eventually("连续点击后单独隐藏侧栏仍保留最后一次选择") {
            !desk.busy && desk.selected == current && !panel.isVisible
        }
        host.show()
    }

    static func rapidSelection(_ desk: Desk, _ a: ManagedWindow, _ b: ManagedWindow) async throws {
        guard let start = a.state?.frame, a.apply(start.offsetBy(dx: 20, dy: 0)) else {
            throw CheckError.failed("准备尚未对齐的窗口")
        }
        desk.select(a.owner)
        try await eventually("第一项确实已开始异步贴合") { desk.group.busy && desk.switchingTo == a.owner }
        desk.select(b.owner)
        try await eventually("切换中再点其他账号，以最后一次点击为准") {
            !desk.busy && desk.selected == b.owner && a.state == b.state && b.owner.liveApplication?.isActive == true
        }
        desk.select(a.owner)
        desk.cycle(1)
        try await eventually("快速连续按快捷键以正在切换的账号为起点") {
            !desk.busy && desk.selected == b.owner
        }
    }

    static func aligned(_ panel: RailPanel, _ client: ManagedWindow) -> Bool {
        guard let frame = client.state?.frame else { return false }
        let rail = panel.frame.flipped(at: DockLayout.screenTop)
        return rail.minY == frame.minY && rail.height == frame.height && rail.maxX + DockLayout.gap == frame.minX
    }

    static func followRail(_ desk: Desk, _ panel: RailPanel, _ client: ManagedWindow) async throws {
        desk.toggleRail()
        try until("收起侧栏后仍与客户端相邻") {
            panel.frame.width == DockLayout.narrow && aligned(panel, client)
        }
        guard let old = client.state?.frame else { throw CheckError.failed("读取客户端初始位置") }
        let resized = old.insetBy(dx: 20, dy: 15)
        // 开启系统 AX 动画时不能连续写入两个属性，按正式切换流程分步移动和缩放。
        let placement = WindowPlacement(target: resized, layout: desk.layout)
        guard await placement.apply(to: client), client.state?.frame == resized else {
            throw CheckError.failed("改变客户端的尺寸")
        }
        try await eventually("客户端移动和缩放后真实侧栏自动跟随") {
            client.state?.frame == resized && aligned(panel, client)
        }
        let start = panel.frame.origin
        let end = CGPoint(x: start.x - 10, y: start.y - 10)
        panel.userMoved?(end, true)
        try until("拖动真实侧栏带动选中的客户端") { panel.frame.origin == end && aligned(panel, client) }
    }
}
