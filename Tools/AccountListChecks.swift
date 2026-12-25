import AppKit
import SwiftUI

// 账号列表的状态、菜单和登录退出入口，全部用虚构账号渲染。
extension RenderChecks {
    static func accountList() async throws {
        let file = root.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let desk = Desk(storage: PreferencesFile(url: file), trusted: true)
        let items = fillAccounts(desk)
        let wide = CGSize(width: DockLayout.wide, height: PanelHost.initialHeight)
        let labels = try accountLabels(desk, "accounts", size: wide)
        try rightClick(desk, size: wide)
        check(labels.contains("工作，已登录 · 已贴合") || labels.contains("工作，已登录"), "已登录的账号显示「已登录」")
        check(labels.contains("家人和朋友，未登录"), "没有运行的账号仍列出并显示「未登录」")
        check(labels.contains("青山，已登录 · 点按打开主窗口"), "关掉主窗口留在后台仍显示「已登录」")
        check(labels.contains("飞鸟，未登录"), "离线 QQ 按上次昵称列出")
        check(labels.contains("微信 3，未登录 · 等待登录"), "停在登录窗口的客户端显示「未登录」")
        _ = try accountLabels(desk, "accounts-night", size: wide)
        desk.toggleRail()
        let narrow = try accountLabels(desk, "accounts-compact", size: CGSize(width: DockLayout.narrow, height: wide.height))
        check(narrow.contains("家人和朋友，未登录") && narrow.contains("微信 3，未登录 · 等待登录"), "窄栏同样标明登录状态")
        accountMenus(desk)
        try await launcherRequests(desk, offline: items)
    }

    // 五个账号分别处于已登录、离线、后台在线、离线 QQ 和登录窗口。
    private static func fillAccounts(_ desk: Desk) -> [Instance] {
        let names = ["WeChat", "WeChat2", "QQ", "QQ", "WeChat3"]
        let items = names.enumerated().map { index, name -> Instance in
            let app = ClientApp(kind: name == "QQ" ? .qq : .wechat, url: URL(fileURLWithPath: "/Applications/\(name).app"))
            return Instance(app: app, pid: Int32(2230 + index), born: Double(index))
        }
        desk.syncInstances(items)
        desk.edit(desk.profiles[0].id, alias: "工作", avatar: nil)
        desk.edit(desk.profiles[1].id, alias: "家人和朋友", avatar: nil)
        desk.scanned([:], sessions: Dictionary(uniqueKeysWithValues: items.prefix(4).map { ($0, .active) }))
        desk.observeAccounts([items[2]: AccountDetails(name: "青山"), items[3]: AccountDetails(name: "飞鸟")])
        let running = [items[0], items[2], items[4]]
        desk.syncInstances(running)
        let choice = WindowChoice(element: AXUIElementCreateApplication(getpid()),
                                  frame: CGRect(x: 0, y: 0, width: 850, height: 680),
                                  main: true, minimized: false, fullscreen: false, resizable: true)
        desk.scanned([items[0]: [choice], items[2]: [], items[4]: []],
                     sessions: [items[0]: .active, items[2]: .active, items[4]: .login])
        return [items[1], items[3]]
    }

    private static func accountLabels(_ desk: Desk, _ name: String, size: CGSize) throws -> [String] {
        var labels: [String] = []
        try take(desk, name, size: size) { labels = editorLabels($0) }
        return labels
    }

    // 在每一行上取出 SwiftUI 实际弹出的右键菜单，不依赖具体的行高。
    private static func rightClick(_ desk: Desk, size: CGSize) throws {
        var menus: [[String]] = []
        try take(desk, "accounts", size: size) { host in
            let step: CGFloat = 20
            for y in stride(from: step, to: size.height, by: step) {
                let point = NSPoint(x: size.width / 2, y: y)
                let event = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 1,
                                               windowNumber: host.window?.windowNumber ?? 0, context: nil,
                                               eventNumber: 1, clickCount: 1, pressure: 1)
                var view = host.superview.flatMap { host.hitTest($0.convert(point, from: nil)) }
                while let current = view, let event {
                    if let menu = current.menu(for: event) { menus.append(menu.items.map(\.title)); break }
                    view = current.superview
                }
            }
        }
        let online = menus.first { $0.contains("切换到工作") } ?? []
        let offline = menus.first { $0.contains("登录家人和朋友") } ?? []
        let waiting = menus.first { $0.contains("登录微信 3") } ?? []
        check(online.contains("退出登录") && online.contains("从列表删除…"), "右键已登录的账号可以退出登录或删除")
        check(offline.contains("从列表删除…") && !offline.contains("退出登录"), "右键未登录的账号可以登录或删除")
        check(waiting.contains("从列表删除…") && !waiting.contains("退出登录"), "右键停在登录窗口的账号时不提供退出")
    }

    private static func accountMenus(_ desk: Desk) {
        let commands = Commands(desk, panel: PanelHost(desk: desk, monitor: WorkspaceMonitor(desk) { [] }))
        func titles(_ name: String) -> [String] {
            guard let row = desk.rows.first(where: { desk.display($0).title == name }) else { return [] }
            return commands.options(row).items.map(\.title)
        }
        check(titles("工作").contains("退出登录") && titles("工作").contains("从列表删除…"), "已登录账号可以退出登录或删除")
        check(titles("家人和朋友").contains("登录") && titles("家人和朋友").contains("从列表删除…") &&
              !titles("家人和朋友").contains("退出登录"), "未登录账号只提供登录和删除")
        check(!titles("微信 3").contains("退出登录") && titles("微信 3").contains("从列表删除…"), "停在登录窗口时没有可退出的账号")
        check(!titles("家人和朋友").contains("头像与昵称…"), "离线账号不提供需要客户端运行的操作")
    }

    // 只验证列表和确认流程，虚构进程不存在，不会触碰真实客户端。
    private static func launcherRequests(_ desk: Desk, offline: [Instance]) async throws {
        let launcher = AccountLauncher(desk)
        guard let row = desk.rows.first(where: { $0.instance == offline[0] }) else { return check(false, "找到离线账号") }
        var asked: [Bool] = []
        launcher.confirmDeletion = { _, notice in asked.append(notice.running); return false }
        launcher.perform(.delete(row.id))
        await launcher.pending?.value
        check(asked == [false] && desk.rows.contains { $0.id == row.id }, "取消确认时不删除账号")
        launcher.confirmDeletion = { _, notice in asked.append(notice.running); return true }
        launcher.perform(.delete(row.id))
        await launcher.pending?.value
        check(asked == [false, false] && !desk.rows.contains { $0.id == row.id }, "确认后从列表移除离线账号")
        launcher.perform(.logout(row.id))
        await launcher.pending?.value
        check(desk.notice != nil && launcher.pending == nil, "账号已不在列表时提示重新选择")
    }
}
