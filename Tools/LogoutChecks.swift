import AppKit

// 退出账号会真正结束进程，只对本次创建的测试进程操作。
extension WindowChecks {
    static func accountLogout() async throws {
        let modes = ["logout", "logout-none", "logout-confirm", "logout-stuck", "logout-login",
                     "logout-disabled", "logout-double"]
        let children = try modes.map(start)
        defer { children.forEach(stop) }
        let found = try children.map { try find($0) }
        let (signed, plain, asking, stuck, waiting) = (found[0], found[1], found[2], found[3], found[4])
        try expect(session(signed) == .active, "真实主窗口判断为已登录")
        try expect(session(waiting) == .login, "真实登录窗口判断为未登录，即使退出菜单可用")
        async let first = NativeLogout.request(signed)
        async let second = NativeLogout.request(plain)
        async let third = NativeLogout.request(asking)
        async let refused = ClientQuit.request(stuck)
        async let disabled = NativeLogout.request(found[5])
        async let double = NativeLogout.request(found[6])
        async let list: Void = logoutFromList()
        async let guarded: Void = refuseWrongAccount()
        let results = await (first, second, third, refused)
        try await list
        try await guarded
        try expect(results.0 == .signedOut(leftover: signed) && session(signed, last: .active) == .login,
                   "只按退出账号菜单，等到登录窗口出现才算退出")
        try expect(results.1 == .absent && !plain.hasExited, "没有退出账号菜单时不误按其他菜单")
        let unusable = await [disabled, double]
        try expect(unusable == [.unavailable, .unavailable] && found[5...6].allSatisfy { !$0.hasExited },
                   "退出菜单不可用或有歧义时如实报告，不当作没有这个菜单")
        try expect(results.2 == .unconfirmed && session(asking) == .active, "客户端等待确认时不当作已经退出")
        try expect(!results.3 && !stuck.hasExited, "客户端拒绝退出时不强制结束进程")
        try expect(await ClientQuit.request(signed) && signed.hasExited, "正常退出留下的登录窗口")
        let labels = ClientStatus.numbers(for: [plain, asking, waiting])
        try expect(labels[plain] == "1" && labels[asking] == "2" && labels[waiting] == "1", "退出菜单只按一次")
    }

    // 与正式程序共用侧栏列表和操作入口，只把确认框换成自动同意。
    private static func logoutFromList() async throws {
        let children = [try start("logout"), try start("logout-none"), try start("logout")]
        defer { children.forEach(stop) }
        let found = try children.map { try find($0) }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let desk = Desk(storage: PreferencesFile(url: file))
        func scan() {
            let live = found.filter { !$0.hasExited }
            let windows = Dictionary(uniqueKeysWithValues: live.map { ($0, WindowScan.choices(for: $0)) })
            desk.syncInstances(live)
            desk.scanned(windows, sessions: ClientSession.states(windows, last: desk.sessions))
        }
        desk.refresh = scan
        try await eventually("三个测试账号均已登录") {
            scan()
            return desk.rows.map(desk.status) == [.active, .active, .active]
        }
        for (index, row) in desk.rows.enumerated() { desk.edit(row.id, alias: "账号 \(index + 1)", avatar: nil) }
        let ids = desk.rows.map(\.id)
        let launcher = AccountLauncher(desk)
        var asked = 0
        launcher.confirmDeletion = { _, _ in true }
        launcher.confirmUnverified = { _ in asked += 1; return true }
        launcher.perform(.logout(ids[0]))
        await launcher.pending?.value
        try expect(asked == 1, "从没读到过昵称的账号，退出前要本人确认")
        try expect(found[0].hasExited && desk.rows.map(\.id) == ids &&
                   desk.rows.map(desk.status) == [.offline, .active, .active], "退出登录后客户端关闭，账号仍在列表里并显示未登录")
        launcher.perform(.logout(ids[1]))
        await launcher.pending?.value
        try expect(found[1].hasExited && desk.rows.map(desk.status) == [.offline, .offline, .active],
                   "没有原生入口的客户端正常退出，其他账号不受影响")
        launcher.perform(.delete(ids[2]))
        await launcher.pending?.value
        try expect(found[2].hasExited && desk.rows.map(\.id) == Array(ids.prefix(2)), "删除时先退出再移出列表")
        scan()
        let saved = Desk(storage: PreferencesFile(url: file)).rows.map(\.title)
        try expect(saved == ["账号 1", "账号 2"], "重开后只剩未删除的账号")
    }

    // 点选的账号和窗口里实际登录的不一致时，不能发出任何退出请求。
    private static func refuseWrongAccount() async throws {
        let child = try start("logout")
        defer { stop(child) }
        let owner = try find(child)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let desk = Desk(storage: PreferencesFile(url: file))
        desk.syncInstances([owner])
        desk.scanned([:], sessions: [owner: .active])
        desk.observeAccounts([owner: AccountDetails(name: "青山")])
        let launcher = AccountLauncher(desk)
        launcher.confirmDeletion = { _, _ in true }
        launcher.readNickname = { _ in "飞鸟" }
        launcher.perform(.delete(desk.rows[0].id))
        await launcher.pending?.value
        try expect(!owner.hasExited && session(owner) == .active && desk.rows.map(\.title) == ["青山", "飞鸟"],
                   "窗口里实际是别人时，不退出也不删除，并更正列表")
        launcher.readNickname = { _ in nil }
        desk.edit(desk.rows[1].id, alias: "备注", avatar: nil)
        desk.unverified = [owner]
        var asked = 0
        launcher.confirmUnverified = { _ in asked += 1; return false }
        launcher.perform(.logout(desk.rows[1].id))
        await launcher.pending?.value
        try expect(asked == 1 && !owner.hasExited, "读不到昵称时先问本人，取消则什么都不做")
        var notices: [RemovalNotice] = []
        launcher.confirmDeletion = { _, notice in notices.append(notice); return false }
        launcher.perform(.delete(desk.rows[1].id))
        await launcher.pending?.value
        try expect(notices == [RemovalNotice(running: true, unverified: true)], "删除确认框说明账号没有核对")
        launcher.confirmUnverified = { _ in
            launcher.readNickname = { _ in "别人" }
            return true
        }
        launcher.perform(.logout(desk.rows[1].id))
        await launcher.pending?.value
        try expect(!owner.hasExited && desk.rows.count == 3, "确认框打开期间换了账号时停下")
        launcher.readNickname = { _ in nil }
        desk.unverified = [owner]
        launcher.confirmUnverified = { _ in asked += 1; return true }
        launcher.perform(.logout(desk.rows[2].id))
        await launcher.pending?.value
        try expect(asked == 2 && owner.hasExited && desk.rows.count == 3, "本人确认后才退出，账号仍在列表")
    }

    private static func session(_ owner: Instance, last: Session? = nil) -> Session? {
        ClientSession.state(of: owner, windows: WindowScan.choices(for: owner), last: last)
    }

    private static func expect(_ value: Bool, _ description: String) throws {
        guard value else { throw CheckError.failed(description) }
        print("通过 · \(description)")
    }
}
