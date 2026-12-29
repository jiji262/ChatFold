import AppKit
import ApplicationServices

@main
@MainActor
enum WindowChecks {
    enum CheckError: Error { case failed(String) }

    static func main() { runChecks(checkAll) }

    private static func checkAll() async -> Int32 {
        do {
            guard AXIsProcessTrusted() else { throw CheckError.failed("当前测试进程无辅助功能权限") }
            // 与 Dock 中的正式应用一致。辅助型进程不会复现后台激活被拒的问题。
            guard NSApp.setActivationPolicy(.regular) else { throw CheckError.failed("切换到普通应用模式") }
            try await automaticDocking()
            try await nativeLogin()
            try await accountLogout()
            try await manualWeChatProfile()
            try await perProcessCounts()
            try await reopenExisting()
            try await independentWindow()
            try await twoWindows()
            try badge()
            print("独立窗口验证通过")
            return 0
        } catch {
            print("验证失败 · \(error)")
            return 1
        }
    }
    static func nativeLogin() async throws {
        let modes: [(String, NativeLogin.Outcome)] = [
            ("login", .windowOnly), ("login-none", .absent),
            ("login-disabled", .disabled), ("login-duplicate", .ambiguous), ("login-changed", .unavailable)
        ]
        for (name, expected) in modes {
            let child = try start(name)
            defer { stop(child) }
            let owner = try find(child, windowCount: 0)
            let result = await NativeLogin.request(owner)
            guard result == expected else { throw CheckError.failed("\(name) 返回 \(result)") }
            if result == .windowOnly && WindowScan.choices(for: owner).isEmpty {
                throw CheckError.failed("延迟创建的登录窗口出现前仍应保持请求中的状态")
            }
            try await eventually("\(name) 仅触发唯一可用的多账号登录菜单") {
                let sent = expected == .windowOnly
                return ClientStatus.numbers(for: [owner])[owner] == (sent ? "2" : "1") &&
                    WindowScan.choices(for: owner).count == (sent ? 1 : 0)
            }
        }
    }

    static func manualWeChatProfile() async throws {
        let child = try start("settings")
        defer { stop(child) }
        let instance = try find(child, windowCount: 0)
        let app = ClientApp(kind: .wechat, url: instance.app.url)
        let owner = Instance(app: app, pid: instance.pid, born: instance.born)
        try await eventually("模拟微信的设置菜单已就绪") {
            ClientStatus.numbers(for: [owner])[owner] == "1"
        }
        do {
            _ = try await ClientProfile.recognize(owner)
            throw CheckError.failed("微信不应支持实时识别")
        } catch ProfileReadError.manualOnly {
            guard ClientStatus.numbers(for: [owner])[owner] == "1", WindowScan.choices(for: owner).isEmpty else {
                throw CheckError.failed("识别请求不得触发微信设置菜单")
            }
            print("通过 · 微信拒绝实时识别且未打开设置")
        }
    }

    static func perProcessCounts() async throws {
        let first = try start("reopen-count-7")
        defer { stop(first) }
        let second = try start("reopen-count-18")
        defer { stop(second) }
        let a = try find(first, windowCount: 0)
        let b = try find(second, windowCount: 0)
        let store = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let desk = Desk(storage: PreferencesFile(url: store))
        let monitor = WorkspaceMonitor(desk) { [a, b] }
        desk.change { $0.hotkeys = false }
        let commands = Commands(desk, panel: PanelHost(desk: desk, monitor: monitor))
        commands.start()
        defer { commands.stop(); monitor.stop(); try? FileManager.default.removeItem(at: store) }
        monitor.refresh()
        guard Set(desk.profiles.map(\.instance)) == [a, b] else {
            throw CheckError.failed("同一客户端的两个进程应各有一个侧栏项")
        }
        try await eventually("同路径两进程关窗后分别显示 7 和 18，读取未读不会打开窗口") {
            desk.unread[a]?.text == "7" && desk.unread[b]?.text == "18" &&
                WindowScan.choices(for: a).isEmpty && WindowScan.choices(for: b).isEmpty
        }
        try until("侧栏未打开时，程序坞显示两个进程的未读总数 25") { NSApp.dockTile.badgeLabel == "25" }
        _ = await WindowReopener.request(b) { true }
        try await eventually("客户端清空数字只移除本账号的红色角标") {
            monitor.refresh()
            return desk.unread[b] == nil && desk.nextUnread == a
        }
        try until("一个账号清零，程序坞同步降到 7") { NSApp.dockTile.badgeLabel == "7" }
        desk.toggleBadges()
        try until("关闭显示未读数会移除程序坞角标") { NSApp.dockTile.badgeLabel == nil }
        desk.toggleBadges()
        desk.badges([], status: [a: "94", b: "6"])
        try until("程序坞未读超过上限显示 99+") { NSApp.dockTile.badgeLabel == "99+" }
        desk.badges([], status: [a: "0", b: "0"])
        try until("所有账号清零，程序坞不显示 0") { NSApp.dockTile.badgeLabel == nil }
        desk.badges([], status: [a: "5"])
        desk.setTrust(false)
        try until("撤销权限立即清空程序坞角标") { NSApp.dockTile.badgeLabel == nil }
    }

    static func badge() throws {
        let child = try start("badge")
        defer { stop(child) }
        let owner = try find(child)
        try until("程序坞真实应用数字角标") {
            let samples = DockReader.labels(for: [owner])
            return BadgeMap.resolve(samples, live: [owner])[owner]?.text == "7"
        }
    }

    static func twoWindows() async throws {
        let a = try start("A")
        defer { stop(a) }
        let b = try start("B")
        defer { stop(b) }
        try await run(a, b)
    }

    static func repeatedShow(_ desk: Desk, _ host: PanelHost, _ owner: Instance) async throws {
        let request = await WindowReopener.request(owner) { true }
        try await eventually("模拟侧栏关闭期间客户端单独打开窗口") {
            request == .requested && WindowScan.choices(for: owner).count == 1
        }
        desk.scanned([owner: WindowScan.choices(for: owner)])
        host.show()
        host.show()
        try await eventually("连续收到两次显示请求也不接管新出现的独立窗口") {
            !desk.busy && desk.attached.isEmpty && desk.selected == nil &&
                WindowScan.choices(for: owner).count == 1
        }
    }

    static func start(_ label: String) throws -> Process {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: CommandLine.arguments[1])
        child.arguments = [label]
        try child.run()
        return child
    }

    static func stop(_ child: Process) {
        if child.isRunning { child.terminate() }
        child.waitUntilExit()
    }

    static func until(_ description: String, _ predicate: () -> Bool) throws {
        let end = Date().addingTimeInterval(3)
        while Date() < end {
            if predicate() { print("通过 · \(description)"); return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.06))
        }
        throw CheckError.failed(description)
    }

    static func find(_ child: Process, windowCount: Int = 1) throws -> Instance {
        var result: Instance?
        try until("发现测试进程，标准窗口数为 \(windowCount)") {
            guard let app = NSRunningApplication(processIdentifier: child.processIdentifier),
                  app.isFinishedLaunching,
                  app.bundleIdentifier == "dev.chatfold.WindowFixture",
                  let url = app.bundleURL, let date = app.instanceStart else { return false }
            let source = ClientApp(kind: .qq, url: url)
            let id = Instance(app: source, pid: app.processIdentifier, born: date)
            guard WindowScan.choices(for: id).count == windowCount else { return false }
            result = id
            return true
        }
        guard let result else { throw CheckError.failed("测试实例已退出") }
        return result
    }

    static func exercise(_ a: ManagedWindow, _ b: ManagedWindow) async throws {
        guard let initialA = a.state, let initialB = b.state, let screen = NSScreen.screens.first else {
            throw CheckError.failed("初始状态")
        }
        let area = screen.visibleFrame.flipped(at: screen.frame.maxY)
        let layout = DockLayout(areas: [area], compact: false)
        let group = WindowGroup()
        let origin = NSWorkspace.shared.frontmostApplication
        defer {
            let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
            if front == a.owner.pid || front == b.owner.pid { _ = origin?.activate(options: []) }
        }
        let first = try await group.select(a, in: layout)
        try until("接入后真实 AX 窗口与侧栏相邻") {
            a.state?.frame.minX == first.rail.maxX + DockLayout.gap && a.state != initialA
        }
        let second = try await group.select(b, in: layout)
        try until("切换不同进程，目标尺寸和位置一致") {
            b.state?.frame == a.state?.frame && second == first
        }
        try await checkBackgroundActivation(group, a, b)
        try await checkObserver(b)
        let point = CGPoint(x: area.minX + 38, y: area.minY + 60)
        let drag = group.drag(to: point, in: layout)
        try until("拖动后读回真实窗口坐标") {
            drag?.rail.origin == point && b.state?.frame.minX == point.x + 244
        }
        let pending = await group.restoreAll(in: layout)
        try until("恢复两扇窗口的原始位置与大小") {
            pending == 0 && a.state == initialA && b.state == initialB
        }
        guard await a.minimize(true) else { throw CheckError.failed("提交最小化") }
        try until("测试窗口最小化") { a.state?.minimized == true }
        _ = try await group.select(a, in: layout)
        try until("选中最小化窗口后恢复显示") { a.state?.minimized == false }
        let failed = await group.restoreAll(in: layout)
        try until("退出还原原始最小化状态") {
            failed == 0 && a.state?.minimized == true && a.state?.frame == initialA.frame
        }
    }

    static func checkBackgroundActivation(_ group: WindowGroup, _ a: ManagedWindow, _ b: ManagedWindow) async throws {
        let layout = DockLayout.desktop(compact: false)
        try await eventually("普通应用退到后台后，目标进程成为前台") {
            !NSApp.isActive && NSWorkspace.shared.frontmostApplication?.processIdentifier == b.owner.pid
        }
        for target in [a, b, a, b] {
            _ = try await group.select(target, in: layout)
            try await eventually("不先激活叠语，直接切到目标进程 \(target.owner.pid)") {
                NSWorkspace.shared.frontmostApplication?.processIdentifier == target.owner.pid
                    && group.active == target.owner && a.state?.frame == b.state?.frame
            }
        }
    }

    static func stacking(_ rail: RailPanel, selected: Instance, other: Instance) async throws {
        let cover = NSWindow(contentRect: rail.frame, styleMask: .borderless, backing: .buffered, defer: false)
        cover.isReleasedWhenClosed = false
        cover.ignoresMouseEvents = true
        // 屏幕列表才按前后顺序返回，完全透明的窗口会被排除。
        let visibleAlpha: CGFloat = 0.04
        let original = rail.alphaValue
        rail.alphaValue = visibleAlpha
        cover.alphaValue = visibleAlpha
        defer { rail.alphaValue = original; cover.close() }
        func above(_ window: NSWindow, _ other: NSWindow) -> Bool {
            let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
            let ids = windows.compactMap { $0[kCGWindowNumber as String] as? Int }
            guard let a = ids.firstIndex(of: window.windowNumber),
                  let b = ids.firstIndex(of: other.windowNumber) else { return false }
            return a < b
        }
        cover.orderFrontRegardless()
        try await eventually("普通窗口可遮挡未置顶的侧栏") { above(cover, rail) }
        guard other.bringToFront() else { throw CheckError.failed("激活非选中窗口") }
        try await eventually("切到其他进程不会把侧栏带到前面") {
            other.liveApplication?.isActive == true && above(cover, rail)
        }
        guard selected.bringToFront() else { throw CheckError.failed("重新激活贴合窗口") }
        try await eventually("回到当前贴合客户端，侧栏回到前面但不抢焦点") {
            selected.liveApplication?.isActive == true && above(rail, cover) && rail.level == .normal
        }
    }

    static func checkObserver(_ window: ManagedWindow) async throws {
        let watcher = WindowWatcher()
        var noticed = false
        watcher.changed = { noticed = true }
        watcher.watch(window)
        defer { watcher.watch(nil) }
        guard let snapshot = window.state,
              window.apply(snapshot.frame.offsetBy(dx: 12, dy: -12)) else {
            throw CheckError.failed("未执行外部移动")
        }
        let end = ContinuousClock.now + .seconds(2)
        while !noticed && ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(50)) }
        guard noticed else { throw CheckError.failed("未收到系统移动事件") }
        print("通过 · 收到跨进程窗口事件")
    }

    static func run(_ first: Process, _ second: Process) async throws {
        let a = try find(first)
        let b = try find(second)
        try until("相同应用下按进程分别识别") { a.app == b.app && a.pid != b.pid }
        let fake = Instance(app: a.app, pid: a.pid, born: a.born - 1)
        try until("启动时间不匹配时拒绝控制重用 PID") { WindowScan.choices(for: fake).isEmpty }
        guard let x = WindowScan.choices(for: a).first, let y = WindowScan.choices(for: b).first else {
            throw CheckError.failed("测试窗口丢失")
        }
        let left = ManagedWindow(a, x)
        let right = ManagedWindow(b, y)
        try await integratedRail(left, right)
        try await exercise(left, right)
    }
}
