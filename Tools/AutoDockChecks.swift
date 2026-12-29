import AppKit

extension WindowChecks {
    static func disableAutomaticDocking(_ desk: Desk, _ host: PanelHost) throws {
        let commands = Commands(desk, panel: host)
        let menu = commands.settings()
        guard let index = menu.items.firstIndex(where: { $0.title == "自动吸附聊天窗口" }),
              menu.item(at: index)?.state == .on else { throw CheckError.failed("默认勾选自动吸附") }
        menu.performActionForItem(at: index)
        guard !desk.preferences.automaticallyDocks else { throw CheckError.failed("关闭自动吸附") }
    }

    static func automaticDocking() async throws {
        let first = try start("auto")
        defer { stop(first) }
        let second = try start("reopen-auto")
        defer { stop(second) }
        let extra = try start("multiple")
        defer { stop(extra) }
        let qq = try find(first)
        let other = try find(second, windowCount: 0)
        let wechat = Instance(app: ClientApp(kind: .wechat, url: other.app.url), pid: other.pid, born: other.born)
        let independent = try find(extra, windowCount: 2)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let desk = Desk(storage: PreferencesFile(url: file))
        let monitor = WorkspaceMonitor(desk) { [wechat, qq, independent] }
        let host = PanelHost(desk: desk, monitor: monitor)
        defer { host.hide(); monitor.stop() }
        guard let choice = WindowScan.choices(for: qq).first else { throw CheckError.failed("QQ 主窗口") }
        let window = ManagedWindow(qq, choice)
        let original = window.state
        let front = NSWorkspace.shared.frontmostApplication
        defer {
            let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
            if pid == qq.pid || pid == wechat.pid { _ = front?.activate(options: []) }
        }
        monitor.start()
        host.show()
        guard let panel = NSApp.windows.compactMap({ $0 as? RailPanel }).first(where: \.isVisible) else {
            throw CheckError.failed("找不到自动贴合侧栏")
        }
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0
        let origin = panel.frame.flipped(at: DockLayout.screenTop).origin
        try await eventually("启动时自动贴合已有主窗口，以侧栏为准，不抢焦点或接管独立窗口") {
            !desk.busy && desk.selected == qq && desk.attached == [qq] && aligned(panel, window)
                && panel.frame.flipped(at: DockLayout.screenTop).origin == origin
                && NSWorkspace.shared.frontmostApplication == front
        }
        try await externalSwitch(desk, wechat, window)
        guard await desk.restoreAll() == 0, window.state == original else { throw CheckError.failed("自动贴合后还原") }
        try activationOnly(window)
        try await manualOverride(window, desk, monitor)
        try await reopenReleased(wechat, desk, host)
        host.hide()
        monitor.stop()
        try await revealFromAnotherSpace(qq)
    }

    private static func revealFromAnotherSpace(_ owner: Instance) async throws {
        guard let main = WindowScan.choices(for: owner, identifyMain: true).first, main.chatMain,
              WindowScan.chatOnAnotherSpace(for: owner) == nil else { throw CheckError.failed("本桌面主窗口识别") }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let desk = Desk(storage: PreferencesFile(url: file))
        let monitor = WorkspaceMonitor(desk) { [owner] }
        let previous = NSApp.windows
        let host = PanelHost(desk: desk, monitor: monitor)
        defer { host.hide(); monitor.stop() }
        guard let panel = NSApp.windows.compactMap({ $0 as? RailPanel }).first(where: { !previous.contains($0) })
        else { throw CheckError.failed("找不到跨桌面测试侧栏") }
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0
        // 只替换桌面探测，唤起、对齐和窗口激活均走真实进程。
        host.findRemoteChat = { candidates in candidates.contains(owner) ? (owner, main) : nil }
        monitor.start()
        guard desk.selected == nil, owner.liveApplication?.isActive == false else {
            throw CheckError.failed("需要未选中且位于后台的目标")
        }
        host.toggle()
        try await eventually("未选中账号时从菜单栏唤起，回到已打开的聊天主窗口") {
            !desk.busy && desk.selected == owner && owner.liveApplication?.isActive == true
                && panel.isVisible && panel.isOnActiveSpace && aligned(panel, ManagedWindow(owner, main))
        }
        host.hide()
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        try await Task.sleep(for: .milliseconds(1300))
        try until("用户主动隐藏后，换桌面和延迟回调都不会重开侧栏") {
            !panel.isVisible && !monitor.panelVisible
        }
        guard await desk.restoreAll() == 0 else { throw CheckError.failed("跨桌面切换后还原") }
    }

    private static func reopenReleased(_ owner: Instance, _ desk: Desk, _ host: PanelHost) async throws {
        guard let choice = WindowScan.choices(for: owner).first,
              await WindowCloser.close([WindowCloser(ManagedWindow(owner, choice))]).count == 1 else {
            throw CheckError.failed("关闭已解除吸附的主窗口")
        }
        desk.refresh()
        try await eventually("已解除的主窗口关闭后进程仍驻留") { desk.choices[owner]?.isEmpty == true }
        try await openExternally(owner)
        try await eventually("解除后再次打开同一进程的主窗口恢复吸附") {
            !desk.busy && desk.selected == owner && desk.attached == [owner]
        }
        host.close()
        try await eventually("关闭侧栏和主窗口") { !desk.busy && desk.attached.isEmpty }
        try await openExternally(owner)
        try await eventually("整组关闭后从外部打开主窗口会重新显示侧栏并吸附") {
            !desk.busy && desk.selected == owner && desk.attached == [owner]
                && NSApp.windows.contains { $0 is RailPanel && $0.isVisible }
        }
        guard await desk.restoreAll() == 0 else { throw CheckError.failed("重开后还原") }
    }

    private static func openExternally(_ owner: Instance) async throws {
        guard await WindowReopener.request(owner, allowed: { true }) == .requested,
              owner.bringToFront() else { throw CheckError.failed("外部打开微信") }
    }

    private static func activationOnly(_ window: ManagedWindow) throws {
        let owner = window.owner
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let desk = Desk(storage: PreferencesFile(url: file))
        let host = PanelHost(desk: desk, monitor: WorkspaceMonitor(desk) { [owner] })
        let commands = Commands(desk, panel: host)
        func discover() {
            desk.syncInstances([owner])
            desk.scanned([owner: WindowScan.choices(for: owner, identifyMain: true)], sessions: [owner: .active])
        }
        discover()
        guard let row = desk.profiles.first, desk.automatic.next(in: desk, front: owner.pid) != nil else {
            throw CheckError.failed("识别可吸附的主窗口")
        }
        let menu = commands.options(row)
        guard let index = menu.items.firstIndex(where: { $0.title == "仅唤起客户端" }) else {
            throw CheckError.failed("缺少仅唤起客户端")
        }
        menu.performActionForItem(at: index)
        try until("仅唤起不触发吸附") { desk.automatic.next(in: desk, front: owner.pid) == nil }
        desk.syncInstances([])
        _ = desk.automatic.next(in: desk, front: nil)
        discover()
        try until("多开时短暂漏掉进程不会取消本窗口的豁免") { desk.automatic.next(in: desk, front: nil) == nil }
    }

    private static func manualOverride(_ window: ManagedWindow, _ desk: Desk, _ monitor: WorkspaceMonitor) async throws {
        desk.automatic.attach(.init(window: window, intent: .background), in: desk, monitor: monitor)
        let requested = desk.requested
        desk.select(window.owner)
        guard requested == nil, desk.pendingSelection?.instance == window.owner else {
            throw CheckError.failed("后台吸附不改变快捷键起点，同账号手动点击必须排队")
        }
        try await eventually("手动点击优先于后台吸附") {
            !desk.busy && desk.selected == window.owner && window.owner.liveApplication?.isActive == true
        }
        guard await desk.restoreAll() == 0 else { throw CheckError.failed("手动切换后还原") }
    }

    private static func externalSwitch(_ desk: Desk, _ owner: Instance, _ qq: ManagedWindow) async throws {
        try await openExternally(owner)
        try await eventually("微信主窗口延迟出现后自动选中并共用显示区") {
            !desk.busy && desk.selected == owner && desk.attached == [owner, qq.owner]
                && desk.group.bound(owner)?.state == qq.state
        }
        guard qq.owner.bringToFront() else { throw CheckError.failed("外部激活 QQ") }
        try await eventually("从系统切回 QQ 后，无需点击侧栏即可选中") {
            !desk.busy && desk.selected == qq.owner && qq.owner.liveApplication?.isActive == true
        }
        try await returnToChatDesktop(desk, qq)
        desk.detach(qq.owner)
        try await eventually("解除贴合会还原窗口") { !desk.busy && !desk.attached.contains(qq.owner) }
        desk.refresh()
        try await Task.sleep(for: .milliseconds(600))
        try until("解除后扫描不会重新吸附") { !desk.busy && !desk.attached.contains(qq.owner) }
    }

    private static func returnToChatDesktop(_ desk: Desk, _ client: ManagedWindow) async throws {
        guard let panel = NSApp.windows.compactMap({ $0 as? RailPanel }).first(where: \.isVisible)
        else { throw CheckError.failed("找不到已贴合的侧栏") }
        // 模拟切换桌面后，账号与几何位置均未变，侧栏却不在当前桌面窗口列表里。
        panel.orderOut(nil)
        guard !panel.isVisible else { throw CheckError.failed("侧栏仍在当前桌面") }
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        try await eventually("切换桌面后已选账号仍在前台，侧栏回到同一桌面") {
            !desk.busy && desk.selected == client.owner && client.owner.liveApplication?.isActive == true
                && panel.isOnActiveSpace && panel.isVisible && aligned(panel, client)
                && panel.level == .normal && !panel.collectionBehavior.contains(.canJoinAllSpaces)
        }
    }
}
