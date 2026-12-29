import AppKit

enum AccountStatus {
    case active, login, offline
    case starting       // 刚启动，还没看到任何窗口
    case checking       // 已运行一段时间，还没读到窗口
    case unidentified   // 有在线客户端还没认出是谁，可能就是它
    case running        // 没有辅助功能权限，只知道客户端在运行
}

// 侧栏的一行是一个账号，不再等同于一个运行中的进程。
extension Desk {
    var rows: [Profile] { preferences.roster.accounts(live: live) }

    func status(of row: Profile) -> AccountStatus {
        guard live.contains(row.instance) else { return strangers(for: row).isEmpty ? .offline : .unidentified }
        guard trusted else { return .running }
        switch sessions[row.instance] {
        case .active: return .active
        case .login: return .login
        case nil: return ClientSession.isSettled(row.instance) ? .checking : .starting
        }
    }

    // 已登录但还没认出是谁的客户端。它可能就是这个账号，此时不能断定账号没有登录。
    private func strangers(for row: Profile) -> [Instance] {
        profiles.filter { other in
            guard other.instance.app == row.instance.app, !other.identified,
                  !trusted || sessions[other.instance] == .active else { return false }
            guard let name = observed[other.instance]?.name else { return true }
            return name == row.knownName
        }.map(\.instance)
    }

    // 主窗口开着却还没核对昵称，不能确定登录的就是这个账号。
    func needsCheck(_ row: Profile) -> Bool {
        row.instance.app.kind == .qq && row.identified && unverified.contains(row.instance) &&
            preferredWindow(row.instance)?.minimized == false
    }

    // 叠语没有运行或没有权限的期间，同一个客户端里可能已经换了账号。旧存档没有昵称，读到后直接补记。
    func recheckAll() {
        unverified.formUnion(preferences.roster.records.filter { $0.nickname != nil }.map(\.instance))
    }

    // 退出或删除之前现读的昵称。和已核对的一致就不改动，保留读到的头像。
    func recheck(_ instance: Instance, name: String) {
        guard observed[instance]?.name != name else { return }
        unverified.insert(instance)
        observeAccounts([instance: AccountDetails(name: name)])
    }

    // 停在登录窗口、又没有归到任何账号的客户端，可以直接拿来登录。
    func isSpareLogin(_ instance: Instance) -> Bool {
        sessions[instance] == .login && profiles.contains { $0.instance == instance && !$0.identified }
    }

    func recognize(_ roster: inout Roster) {
        // 未授权时分不清登录窗口和主窗口，运行过就先记住。
        if !trusted && !needsWelcome { roster.confirm(live) }
        guard trusted, !observed.isEmpty else { return }
        if preferences.matchQQProfiles == true {
            roster.link(observed, live: live)
            roster.match(observed, live: live)
        }
        let waiting = Set(sessions.filter { $0.value == .login }.keys)
        roster.identify(observed, live: live, waiting: waiting)
    }

    // 把点选的账号交给刚打开的客户端，读到本人昵称后再核对。
    func assign(_ id: UUID, to instance: Instance) {
        unverified.insert(instance)
        updateRoster { $0.assign(id, to: instance) }
    }

    func remove(_ id: UUID) {
        updateRoster { $0.remove(id) }
    }

    func open(_ row: Profile) {
        switch status(of: row) {
        case .offline: action(.login(row.id))
        case .unidentified:
            // 先把没认出来的客户端带到前面核对。已经带来过仍认不出，才另开登录窗口。
            guard trusted, let stranger = strangers(for: row).first(where: {
                !group.manuallySelected($0) && failedSelection?.instance != $0
            }) else { return action(.login(row.id)) }
            select(stranger)
            inform("先打开这个\(row.instance.app.kind.name)，核对是不是「\(row.title)」")
        case .login: showLogin(row.instance)
        case .starting: activate(row.instance)
        case .active, .checking, .running: select(row.instance)
        }
    }

    // 登录由客户端自己完成，这里只把它的登录窗口带到前面。
    func showLogin(_ owner: Instance) {
        inform("请在\(owner.app.kind.name)中完成登录")
        Task {
            if await WindowReopener.openUnique(owner) { return }
            _ = owner.bringToFront()
            // 多开时不能按路径重开，登录窗口被关掉后从菜单栏图标找回。
            _ = await WindowReopener.request(owner) { !self.quitting }
        }
    }
}
