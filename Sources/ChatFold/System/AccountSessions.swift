import AppKit

// 侧栏上对单个账号的登录、退出和删除。
extension AccountLauncher {
    // 客户端没运行就打开它。同一个应用已有账号在线时，只能由在线的账号发起多开。
    func login(_ id: UUID) async throws {
        // 点击前客户端可能刚被手动打开，先同步一次，避免重复登录。
        let known = desk.live
        desk.refresh()
        guard let row = account(id) else { return }
        guard row.instance.hasExited else { return desk.open(row) }
        let app = row.instance.app
        let running = known.union(ClientCatalog.running()).filter { $0.app == app && !$0.hasExited }
            .sorted { $0.born < $1.born }
        let owner = running.first { desk.sessions[$0] == .active } ?? running.first { desk.sessions[$0] == nil }
        // 先用上闲置的登录窗口。没有在线账号能发起多开时，也只能改用已有的登录窗口。
        if let window = running.first(where: desk.isSpareLogin) ?? (owner == nil ? running.first : nil) {
            desk.assign(id, to: window)
            return desk.showLogin(window)
        }
        if let owner {
            desk.accountActivity = "正在打开\(app.kind.name)登录窗口…"
            let result = await NativeLogin.request(owner)
            guard !desk.quitting else { return }
            desk.accountActivity = nil
            return try await handleLogin(result, owner: owner, for: row)
        }
        let process = try await open(app, copy: copies.list().first { $0.app == app })
        guard !desk.quitting else { return }
        if let instance = process?.instance(of: app) { desk.assign(id, to: instance) }
        desk.inform("请在\(app.kind.name)中完成登录")
    }

    func logout(_ id: UUID) async {
        guard let row = account(id), let certain = await isSameAccount(row) else { return }
        if !certain {
            // 确认框打开期间可能去客户端里换了账号，关闭后再核对一次。
            guard confirmUnverified(row), await isSameAccount(row) != nil else { return }
        }
        guard !desk.quitting else { return }
        await leave(row)
    }

    func delete(_ id: UUID) async {
        guard let row = account(id), let certain = await isSameAccount(row) else { return }
        let notice = RemovalNotice(
            running: !row.instance.hasExited, unverified: !certain,
            maybeOnline: desk.status(of: row) == .unidentified, copy: copies.contains(row.instance.app.url)
        )
        guard confirmDeletion(row, notice), await isSameAccount(row) != nil, !desk.quitting else { return }
        // 客户端还在运行时先移除，下次扫描又会把它列出来。
        guard await leave(row) else { return }
        desk.remove(id)
        desk.inform("已从列表删除「\(row.title)」")
    }

    private func account(_ id: UUID) -> Profile? {
        let row = desk.rows.first { $0.id == id }.map(desk.display)
        if row == nil { desk.inform("账号列表刚刚更新，请重新选择") }
        return row
    }

    // 登录窗口里可能换过账号。退出前现读一次昵称，对不上就停下，绝不退错人。
    // 返回 nil 表示已经不是这个账号，false 表示读不到昵称、无法核对。
    private func isSameAccount(_ row: Profile) async -> Bool? {
        let owner = row.instance
        guard owner.app.kind == .qq, desk.sessions[owner] != .login, !owner.hasExited else { return true }
        guard desk.trusted else { askPermission("退出账号"); return nil }
        guard let saved = desk.preferences.roster.records.first(where: { $0.id == row.id }), saved.identified
        else { return true }
        let read = readNickname
        let name = await Task.detached(priority: .userInitiated) { read(owner) }.value
        if let name { desk.recheck(owner, name: name) }
        // 应用列表短暂漏掉这个进程时归属来不及更正，所以昵称也直接比较。
        guard isBound(row), name == nil || saved.nickname == nil || saved.nickname == name else {
            desk.inform("这个\(owner.app.kind.name)现在登录的是「\(name ?? "其他账号")」，请重新选择")
            return nil
        }
        return name != nil || (saved.nickname != nil && !desk.unverified.contains(owner))
    }

    // 确认框打开期间列表可能变化，发出退出请求前再确认一次归属。
    private func isBound(_ row: Profile) -> Bool {
        desk.rows.contains { $0.id == row.id && $0.instance == row.instance }
    }

    @discardableResult
    private func leave(_ row: Profile) async -> Bool {
        let owner = row.instance
        guard !owner.hasExited else { return true }
        guard isBound(row) else {
            desk.inform("账号列表刚刚更新，请重新选择")
            return false
        }
        desk.accountActivity = "正在退出「\(row.title)」…"
        var process: Instance? = owner
        var blocked = false
        if desk.sessions[owner] != .login {
            switch await NativeLogout.request(owner) {
            case .signedOut(let leftover):
                desk.reflectSessions(desk.sessions.merging([owner: .login]) { _, new in new })
                process = leftover
            case .absent: break
            // 微信本来就靠退出客户端来退出。QQ 没按到退出账号就关掉，下次会自动登录回来。
            case .unavailable: blocked = owner.app.kind == .qq
            case .unconfirmed: blocked = true
            }
        }
        // 退出账号后只剩一个空的登录窗口，和没有原生入口的微信一样正常退出客户端。
        if !blocked, let process { blocked = !(await ClientQuit.request(process)) }
        guard !desk.quitting else { return false }
        desk.accountActivity = nil
        if blocked { explainBlocked(row) }
        else { desk.inform("已退出「\(row.title)」") }
        return !blocked
    }

    private func explainBlocked(_ row: Profile) {
        let kind = row.instance.app.kind.name
        AccountDialogs.explain("「\(row.title)」还没有退出", """
            \(kind)可能正在等你确认，请先处理它的提示再试一次，也可以直接在\(kind)里退出。

            叠语不会强制结束客户端，以免丢失数据。
            """)
        _ = row.instance.bringToFront()
    }
}
