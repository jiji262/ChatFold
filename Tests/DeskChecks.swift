#if !CORE_ONLY
import AppKit
#if !STANDALONE
@testable import ChatFold
#endif

extension Suite {
    func manualWeChatProfiles() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let desk = Desk(storage: PreferencesFile(url: file), trusted: true)
        desk.change { $0.matchQQProfiles = true }
        let first = instance("WeChat", 21)
        let second = instance("WeChat2", 22)
        let qq = instance("QQ", 23)
        let window = WindowChoice(element: AXUIElementCreateApplication(getpid()), frame: firstState.frame,
                                  main: true, minimized: false, fullscreen: false, resizable: true)
        var checks = 0
        func canCapture() -> Bool { checks += 1; return false }
        desk.syncInstances([first, second])
        desk.scanned([first: [window], second: [window]])
        desk.accounts.inspect(desk, canCapture: canCapture)
        expect(checks == 0, "仅有微信窗口时，开启 QQ 自动匹配也不检查录屏权限")
        let row = desk.profiles[0]
        let draft = ProfileDraft(row, desk: desk)
        draft.name = "  工作微信  "
        expect(desk.save(row, details: draft.details, automatic: draft.automaticChange) &&
               desk.profiles[0].alias == "工作微信" && !desk.profiles[1].customized,
               "微信无需导入截图即可手动保存备注，另一份微信不受影响")
        desk.syncInstances([first, second, qq])
        desk.scanned([first: [window], second: [window], qq: [window]])
        desk.accounts.inspect(desk, canCapture: canCapture)
        desk.accounts.stop()
        expect(checks == 1, "有 QQ 主窗口时仍检查自动匹配所需的录屏权限")
    }

    func deskBehavior() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = folder.appendingPathComponent("state.json")
        defer {
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: folder)
        }
        let desk = Desk(storage: PreferencesFile(url: file), trusted: false)
        expect(desk.needsWelcome, "未授权时展示指引")
        let a = instance("WeChat", 13)
        let b = instance("QQ", 15)
        desk.syncInstances([a, b])
        expect(desk.profiles.count == 2, "没有窗口也能看到所有运行中的实例")
        expect(desk.group.members.isEmpty, "扫描不会主动接管用户窗口")
        desk.skipWelcome()
        expect(!desk.needsWelcome && !desk.trusted, "可暂不授权，不能误报权限")
        guard let first = desk.profiles.first, let second = desk.profiles.last else { return }
        desk.edit(first.id, alias: "家人", avatar: nil)
        desk.reorder(second.id, to: first.id)
        expect(desk.profiles.last?.title == "家人", "拖动排序后仍关联原有备注")
        desk.syncInstances([b])
        let reopened = Desk(storage: PreferencesFile(url: file), trusted: true)
        reopened.syncInstances([a, b])
        expect(reopened.profiles.map(\.title) == ["QQ 1", "家人"], "重开后恢复排序与标识")
        expect(!reopened.needsWelcome, "授权后直接使用侧栏")
    }
}
#endif

#if !CORE_ONLY
extension Suite {
    func multiLaunch() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = folder.appendingPathComponent("state.json")
        defer {
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: folder)
        }
        let first = instance("QQ", 21)
        let second = instance("QQ", 23)
        let desk = Desk(storage: PreferencesFile(url: file), trusted: false)
        desk.syncInstances([first])
        expect(!FileManager.default.fileExists(atPath: file.path), "首次发现本地实例不主动写入设置")
        desk.edit(desk.profiles[0].id, alias: "团队", avatar: nil)
        desk.syncInstances([first, second])
        let reopened = Desk(storage: PreferencesFile(url: file), trusted: false)
        reopened.syncInstances([second])
        expect(reopened.profiles.first?.customized == false, "单开转多开即使未编辑，退出后也不串号")
        expect(reopened.saved(for: reopened.profiles[0]).first?.title == "团队", "旧标识仍可手动认领")
    }

    func badgesWhileRunning() async {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let desk = Desk(storage: PreferencesFile(url: file), trusted: true)
        let owner = instance("QQ", 44)
        let another = instance("QQ", 45)
        let sample = DockLabel(url: owner.app.url, label: "12")
        desk.syncInstances([owner])
        desk.badges([sample])
        expect(desk.nextUnread == owner, "客户端没有打开窗口时默认也显示可信的未读数")
        _ = try? await desk.group.select(FixtureWindow(owner, firstState), in: display)
        desk.reflectGroup()
        desk.badges([sample])
        expect(desk.nextUnread == owner, "贴合不清空未读数")
        desk.toggleBadges()
        desk.badges([sample])
        expect(desk.nextUnread == nil, "关闭未读提醒后忽略扫描结果")
        let reload = Desk(storage: PreferencesFile(url: file), trusted: true)
        reload.syncInstances([owner])
        reload.badges([sample])
        expect(reload.nextUnread == nil, "重启仍尊重显式关闭")
        desk.toggleBadges()
        desk.badges([sample])
        expect(desk.nextUnread == owner, "启用后显示唯一窗口的角标")
        desk.syncInstances([owner, another])
        expect(desk.nextUnread == nil, "同路径多开时立刻清掉旧角标")
        desk.badges([sample])
        expect(desk.nextUnread == nil, "异步返回的旧角标也不能归给同路径多开")
        desk.syncInstances([owner])
        desk.badges([sample])
        desk.setTrust(false)
        expect(desk.nextUnread == nil, "撤销授权后不再保留角标")
    }

    func unreadNavigation() async {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let desk = Desk(storage: PreferencesFile(url: file), trusted: true)
        let first = instance("WeChat", 81)
        let second = instance("QQ", 82)
        let third = instance("QQ", 83)
        desk.syncInstances([first, second, third])
        desk.badges([], status: [first: "3", second: "18", third: "3"])
        expect(desk.nextUnread == second, "首次切换优先打开未读最多的账号")
        _ = try? await desk.group.select(FixtureWindow(second, firstState), in: display)
        desk.reflectGroup()
        expect(desk.nextUnread == first, "当前账号还有未读时，继续切换到下一个，同数按侧栏顺序")
        desk.switchingTo = first
        expect(desk.nextUnread == third, "快速连按从正在切换的目标继续，不漏掉第三个未读账号")
        desk.pendingSelection = (third, nil)
        expect(desk.nextUnread == second, "切到末尾后再按回到首个未读账号")
        desk.pendingSelection = nil
        desk.switchingTo = nil
        desk.failedSelection = (first, nil)
        expect(desk.nextUnread == third, "未读窗口无法贴合时，下次点按跳过失败项")
        desk.failedSelection = nil
        desk.reorder(desk.rows[2].id, to: desk.rows[0].id)
        expect(desk.nextUnread == third, "未读数相同的账号跟随用户调整后的顺序")
        expect(Unread.total(desk.unread.values) == "24", "切换和排序不会替用户清除消息")
        desk.badges([], status: [first: "3"])
        desk.failedSelection = (first, nil)
        expect(desk.nextUnread == first, "只剩一个未读账号时，失败后仍可重试")
    }

    func badgesAfterLogout() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let desk = Desk(storage: PreferencesFile(url: file), trusted: true)
        let first = instance("QQ", 91)
        let second = instance("QQ", 92)
        desk.syncInstances([first, second])
        desk.reflectSessions([first: .active, second: .active])
        let status = [first: "88", second: "5"]
        desk.badges([], status: status)
        desk.reflectSessions([first: .login, second: .active])
        expect(desk.nextUnread == second && desk.unread[first] == nil, "回到登录页立即清除原账号的未读提醒")
        desk.badges([], status: status)
        expect(Unread.total(desk.unread.values) == "5", "登录窗口不接受迟到的未读数，另一个进程正常显示")
        desk.badges([DockLabel(url: first.app.url, label: "88")])
        expect(desk.nextUnread == nil, "有一个进程退回登录页也不能把共享的程序坞角标转给另一个账号")
        desk.reflectSessions([first: .active, second: .active])
        desk.badges([], status: [first: "2"])
        expect(desk.nextUnread == first, "重新登录后恢复未读提醒")
    }

    func travel() {
        let items = [instance("QQ", 2), instance("WeChat", 7), instance("QQ", 9)]
        expect(Travel.next(in: items, after: items[2], step: 1) == items.first, "切换到最后一个后回到首个")
        expect(Travel.next(in: items, after: items[0], step: -1) == items.last, "反向切换从首个回到末个")
        expect(Travel.next(in: items, after: nil, step: -1) == items.last, "无选中项时向前从末尾开始")
        expect(Travel.next(in: items, after: items[1], step: 1) == items.last, "按拖动后的顺序切换")
        expect(Travel.next(in: [], after: nil, step: 1) == nil, "无可切换窗口时安全返回")
    }
}
#endif
