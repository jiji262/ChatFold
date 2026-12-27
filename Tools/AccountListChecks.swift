import AppKit
import SwiftUI

// 账号列表的状态、菜单和登录退出入口，全部用虚构账号渲染。
extension RenderChecks {
    static func sidebarShortcuts() async throws {
        let file = root.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let desk = Desk(storage: PreferencesFile(url: file), trusted: true)
        try emptyActions(desk)
        try compactIdentities()
        _ = fillAccounts(desk)
        let wide = CGSize(width: DockLayout.wide, height: PanelHost.initialHeight)
        let narrow = CGSize(width: DockLayout.narrow, height: wide.height)
        let work = desk.profiles[0].instance
        let personal = desk.profiles[1].instance
        let layout = DockLayout(areas: [CGRect(x: 0, y: 0, width: 1440, height: 900)], compact: false)
        let frame = CGRect(x: 300, y: 50, width: 850, height: 680)
        _ = try await desk.group.select(FixtureWindow(work, WindowState(frame: frame)), in: layout)
        desk.reflectGroup()
        desk.badges([], status: [work: "99+", personal: "5"])
        let label = "未读 99+，切换到青山"
        let labels = try accountLabels(desk, "inbox", size: wide)
        check(labels.contains(label), "展开侧栏可直接切换到另一个未读账号，并保留合计上限")
        _ = try accountLabels(desk, "inbox-night", size: wide)
        desk.toggleRail()
        let compact = try accountLabels(desk, "inbox-compact", size: narrow)
        check(compact.contains(label), "窄栏保留未读切换入口和目标账号")
        desk.toggleBadges()
        let off = try accountLabels(desk, "inbox-off", size: narrow)
        check(!off.contains(where: { $0.contains("未读") }), "关闭未读显示后角标和切换入口均消失")
        try progressNotice(desk, size: narrow)
        try limitedSidebar(desk)
    }

    private static func progressNotice(_ desk: Desk, size: CGSize) throws {
        let progress = "正在打开微信…"
        desk.accountActivity = progress
        try take(desk, "compact-progress", size: size) { host in
            check(press(progress, in: host), "窄栏可以点按查看账号操作进度")
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            desk.accountActivity = nil
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            check(!editorLabels(host).contains(progress), "操作结束后不保留展开过的旧进度")
        }
    }

    private static func limitedSidebar(_ desk: Desk) throws {
        desk.setTrust(false)
        desk.skipWelcome()
        let message = "请授权辅助功能以准确切换到这个账号"
        desk.inform(message)
        let narrow = CGSize(width: DockLayout.narrow, height: DockLayout.minimum.height)
        let labels = try accountLabels(desk, "compact-limited", size: narrow)
        check(labels.contains("授权后可贴合窗口"), "窄栏不依赖锁形图标传达授权入口")
        check(labels.contains(message), "窄栏可直接读出完整提示，不依赖鼠标悬停")
        desk.toggleRail()
        let wide = CGSize(width: DockLayout.wide, height: DockLayout.minimum.height)
        let expanded = try accountLabels(desk, "limited", size: wide)
        check(expanded.contains("工作，运行中 · 仅切换应用"), "只知道客户端在运行时说明可用操作，不宣称已登录")
    }

    private static func compactIdentities() throws {
        let file = root.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let desk = Desk(storage: PreferencesFile(url: file), trusted: true)
        let app = ClientApp(kind: .wechat, url: URL(fileURLWithPath: "/Applications/WeChat.app"))
        let owner = Instance(app: app, pid: 2280, born: 10)
        desk.syncInstances([owner])
        desk.reflectSessions([owner: .active])
        desk.toggleRail()
        let size = CGSize(width: DockLayout.narrow, height: PanelHost.initialHeight)
        func portrait(_ alias: String, avatar: Data? = nil) throws -> Data {
            desk.edit(desk.rows[0].id, alias: alias, avatar: avatar)
            try take(desk, "portrait", size: size)
            return try Data(contentsOf: root.appendingPathComponent("portrait.png"))
        }
        let work = try portrait("工作")
        let home = try portrait("家人")
        check(work != home, "窄栏没有照片时，改备注能直观看到标识变化")
        let icon = try Data(contentsOf: URL(fileURLWithPath: ".build/ChatFold.icns"))
        let photo = try portrait("工作", avatar: icon)
        let renamed = try portrait("家人", avatar: icon)
        check(photo != work && photo == renamed, "有头像时显示原图，改备注不会遮住或替换头像")
    }

    private static func emptyActions(_ desk: Desk) throws {
        let wide = CGSize(width: DockLayout.wide, height: PanelHost.initialHeight)
        var labels: [String] = []
        var taps: [ClientKind] = []
        desk.action = { if case .add(let kind) = $0 { taps.append(kind) } }
        try take(desk, "empty-night", size: wide) { view in
            labels = editorLabels(view)
            for title in ["添加微信账号", "添加 QQ 账号"] { _ = press(title, in: view) }
        }
        check(taps == [.wechat, .qq], "两个客户端按钮分别发起对应的添加操作")
        check(labels.contains("添加微信账号") && labels.contains("添加 QQ 账号"), "首次使用可以直接选择客户端")
        check(labels.contains("设置") && labels.contains("更多添加方式"), "空列表保留设置和其他客户端入口")
        desk.setTrust(false)
        desk.skipWelcome()
        let short = CGSize(width: DockLayout.wide, height: DockLayout.minimum.height)
        let limited = try accountLabels(desk, "empty-limited", size: short)
        check(limited.contains("授权后可贴合窗口") && limited.contains("添加 QQ 账号"), "仅切换应用时也能添加账号和再次授权")
        desk.setTrust(true)
        desk.action = { _ in }
    }

    private static func press(_ title: String, in root: AnyObject) -> Bool {
        if root.accessibilityLabel?() == title || root.accessibilityTitle?() == title {
            if root.accessibilityPerformPress?() == true { return true }
        }
        return (root.accessibilityChildren?() ?? []).contains { press(title, in: $0 as AnyObject) }
    }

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
