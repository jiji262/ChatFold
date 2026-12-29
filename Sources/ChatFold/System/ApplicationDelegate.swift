import AppKit

@MainActor
final class ApplicationDelegate: NSObject, NSApplicationDelegate {
    private let desk = Desk()
    private lazy var monitor = WorkspaceMonitor(desk)
    private lazy var rail = PanelHost(desk: desk, monitor: monitor)
    private lazy var commands = Commands(desk, panel: rail)

    func applicationDidFinishLaunching(_ notification: Notification) {
        installTextMenu()
        monitor.start()
        commands.start()
        let event = NSAppleEventManager.shared().currentAppleEvent
        let reason = event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
        if reason == keyAELaunchedAsLogInItem || reason == keyAELaunchedAsServiceItem { rail.show() }
        else { rail.reveal() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        rail.reveal()
        monitor.refresh()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !desk.quitting else { return .terminateLater }
        let launch = commands.launcher.pending
        if !desk.busy && desk.group.members.isEmpty && launch == nil { return .terminateNow }
        desk.quitting = true
        desk.pendingSelection = nil
        launch?.cancel()
        Task {
            await launch?.value
            while desk.busy { try? await Task.sleep(for: .milliseconds(50)) }
            let remaining = await desk.restoreAll()
            let exit = remaining == 0 || confirmQuit(remaining)
            if !exit { desk.quitting = false; monitor.refresh() }
            sender.reply(toApplicationShouldTerminate: exit)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor.stop()
        commands.stop()
    }

    private func confirmQuit(_ count: Int) -> Bool {
        let alert = NSAlert()
        alert.messageText = "仍有 \(count) 个窗口未恢复"
        alert.informativeText = "请确认辅助功能已授权，客户端可响应且已退出全屏。直接退出会保留这些窗口现在的位置。"
        alert.addButton(withTitle: "取消退出")
        alert.addButton(withTitle: "仍然退出")
        NSApp.activate()
        return alert.runModal() == .alertSecondButtonReturn
    }

    private func installTextMenu() {
        let main = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出叠语", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.section("叠语", appMenu)
        let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.section("编辑", edit)
        let window = NSMenu(title: "窗口")
        window.item("关闭窗口") { [weak self] in
            if let key = NSApp.keyWindow { key.performClose(nil) }
            else { self?.rail.close() }
        }.keyEquivalent = "w"
        main.section("窗口", window)
        NSApp.mainMenu = main
    }
}
