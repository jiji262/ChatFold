#if !CORE_ONLY
import AppKit
#if !STANDALONE
@testable import ChatFold
#endif

extension Suite {
    func accountRows() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let desk = Desk(storage: PreferencesFile(url: file), trusted: true)
        let chat = instance("WeChat", 401)
        let qq = instance("QQ", 402)
        desk.syncInstances([chat, qq])
        expect(desk.rows.map(desk.status) == [.checking, .checking], "看到窗口之前不断言登录状态")
        let fresh = Instance(app: chat.app, pid: 403, born: Date().timeIntervalSince1970)
        desk.syncInstances([fresh])
        expect(desk.status(of: desk.rows[0]) == .starting, "刚启动的客户端显示正在启动")
        desk.syncInstances([chat, qq])
        desk.scanned([:], sessions: [chat: .active, qq: .login])
        expect(desk.rows.map(desk.status) == [.active, .login], "停在登录窗口的客户端显示为未登录")
        desk.cycle(1)
        expect(desk.requested == nil, "快捷键不会切到登录窗口")
        desk.syncInstances([])
        expect(desk.rows.map(\.instance) == [chat] && desk.status(of: desk.rows[0]) == .offline,
               "退出客户端后保留登录过的账号，没登录过的不留下")
        let reopened = Desk(storage: PreferencesFile(url: file), trusted: true)
        expect(reopened.rows.map(\.id) == desk.rows.map(\.id), "重新打开叠语就列出之前登录过的账号")
        var requested: UUID?
        reopened.action = { if case .login(let id) = $0 { requested = id } }
        reopened.open(reopened.rows[0])
        expect(requested == reopened.rows[0].id, "点击未登录的账号进入登录流程")
        reopened.remove(reopened.rows[0].id)
        let again = Desk(storage: PreferencesFile(url: file), trusted: true)
        expect(reopened.rows.isEmpty && again.rows.isEmpty, "删除后重开叠语也不再列出")
    }

    func accountSwitching() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let desk = Desk(storage: PreferencesFile(url: file), trusted: true)
        let process = instance("QQ", 411)
        desk.syncInstances([process])
        desk.scanned([:], sessions: [process: .active])
        desk.observeAccounts([process: AccountDetails(name: "青山")])
        let first = desk.rows[0].id
        desk.scanned([:], sessions: [process: .login])
        expect(desk.status(of: desk.rows[0]) == .login && desk.observed.isEmpty, "在客户端里退出账号后同步为未登录")
        desk.observeAccounts([process: AccountDetails(name: "青山")])
        expect(desk.observed.isEmpty && desk.unverified == [process], "退出后才返回的旧昵称不能当作新登录的账号")
        desk.scanned([:], sessions: [process: .active])
        desk.observeAccounts([process: AccountDetails(name: "飞鸟")])
        expect(desk.rows.map(\.title) == ["青山", "飞鸟"] && desk.rows.map(desk.status) == [.offline, .active],
               "同一个窗口换了账号登录，两个账号各占一行")
        desk.syncInstances([])
        let next = instance("QQ", 412)
        desk.syncInstances([next])
        desk.assign(first, to: next)
        desk.scanned([:], sessions: [next: .active])
        expect(desk.rows.count == 2 && desk.status(of: desk.rows[0]) == .active, "从侧栏登录的账号立即对应到新窗口")
        desk.observeAccounts([next: AccountDetails(name: "青山")])
        expect(desk.rows.map(\.id).first == first && desk.unverified.isEmpty, "昵称一致即完成核对")
    }

    // 叠语没有运行时，QQ 的同一个进程里可能已经换了账号。
    func switchedWhileClosed() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let process = instance("QQ", 415)
        let window = WindowChoice(element: AXUIElementCreateApplication(getpid()), frame: firstState.frame,
                                  main: true, minimized: false, fullscreen: false, resizable: true)
        let desk = Desk(storage: PreferencesFile(url: file), trusted: true)
        desk.syncInstances([process])
        desk.scanned([:], sessions: [process: .active])
        desk.observeAccounts([process: AccountDetails(name: "青山")])
        desk.edit(desk.rows[0].id, alias: "工作", avatar: nil)
        let reopened = Desk(storage: PreferencesFile(url: file), trusted: true)
        reopened.syncInstances([process])
        reopened.scanned([process: [window]], sessions: [process: .active])
        expect(reopened.needsCheck(reopened.rows[0]), "重开叠语后先核对，不直接沿用上次的归属")
        reopened.observeAccounts([process: AccountDetails(name: "飞鸟")])
        expect(reopened.rows.map(\.title) == ["工作", "飞鸟"] && reopened.rows.map(reopened.status) == [.offline, .active],
               "期间换过账号时，新账号不冒用旧备注")
        expect(!reopened.needsCheck(reopened.rows[1]), "核对后恢复正常显示")
        reopened.recheck(process, name: "飞鸟")
        expect(reopened.rows.count == 2 && reopened.unverified.isEmpty, "操作前再读一次，昵称没变就不改动")
        reopened.recheck(process, name: "青山")
        expect(reopened.rows.map(reopened.status) == [.active, .offline], "操作前发现换了账号时立即更正归属")
        reopened.setTrust(false)
        reopened.setTrust(true)
        expect(reopened.unverified.contains(process), "撤销再授予权限后重新核对，期间可能换过账号")
    }

    // 旧版存档没有昵称，升级后不能只凭别的存档重名就改掉原来的归属。
    func upgradedAccounts() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let store = PreferencesFile(url: file)
        let process = instance("QQ", 416)
        let stale = instance("QQ", 417)
        var old = Preferences()
        let rows = old.roster.synchronize([process, stale])
        old.roster.update(rows[0].id, alias: "工作", avatar: nil)
        old.roster.update(rows[1].id, alias: "青山", avatar: nil)
        try? store.write(old)
        let desk = Desk(storage: store, trusted: true)
        desk.syncInstances([process])
        desk.scanned([:], sessions: [process: .active])
        desk.observeAccounts([process: AccountDetails(name: "青山")])
        expect(desk.rows.map(desk.status) == [.active, .offline] && desk.rows[0].nickname == "青山",
               "升级后保留原来的归属并补记昵称")
    }

    func unidentifiedAccounts() async {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let desk = Desk(storage: PreferencesFile(url: file), trusted: true)
        let old = instance("QQ", 421)
        desk.syncInstances([old])
        desk.scanned([:], sessions: [old: .active])
        desk.observeAccounts([old: AccountDetails(name: "青山")])
        let stranger = instance("QQ", 422)
        desk.syncInstances([stranger])
        desk.scanned([stranger: []], sessions: [stranger: .login])
        expect(desk.status(of: desk.rows[0]) == .offline, "别的登录窗口不影响未登录状态")
        desk.scanned([stranger: []], sessions: [stranger: .active])
        expect(desk.status(of: desk.rows[0]) == .unidentified, "有在线 QQ 没认出是谁时，不断言账号未登录")
        var requested = 0
        desk.action = { if case .login = $0 { requested += 1 } }
        desk.open(desk.rows[0])
        expect(requested == 0, "先核对没认出来的 QQ，不急着再开登录窗口")
        let window = FixtureWindow(stranger, firstState)
        _ = try? await desk.group.select(window, in: display, intent: .background)
        desk.reflectGroup()
        desk.open(desk.rows[0])
        expect(requested == 0, "后台吸附未识别的 QQ 不等于用户已核对")
        let launcher = AccountLauncher(desk)
        var notices: [RemovalNotice] = []
        launcher.confirmDeletion = { _, notice in notices.append(notice); return false }
        launcher.perform(.delete(desk.rows[0].id))
        await launcher.pending?.value
        expect(notices.first?.maybeOnline == true, "删除待识别的账号时，说明在线的那个 QQ 不会退出")
        _ = try? await desk.group.select(window, in: display)
        desk.reflectGroup()
        desk.open(desk.rows[0])
        expect(requested == 1, "已经带到前面仍认不出来时，允许重新登录")
        desk.observeAccounts([stranger: AccountDetails(name: "飞鸟")])
        expect(desk.rows.map(desk.status) == [.offline, .active], "认出是别人后恢复为未登录")
    }

    func limitedAccounts() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let desk = Desk(storage: PreferencesFile(url: file), trusted: false)
        desk.skipWelcome()
        desk.syncInstances([instance("WeChat", 431)])
        desk.syncInstances([instance("WeChat", 431)])
        expect(desk.status(of: desk.rows[0]) == .running, "没有辅助功能权限时只说明客户端在运行")
        let reopened = Desk(storage: PreferencesFile(url: file), trusted: false)
        expect(reopened.rows.count == 1 && reopened.status(of: reopened.rows[0]) == .offline,
               "没有辅助功能权限也能列出用过的账号")
    }
}
#endif
