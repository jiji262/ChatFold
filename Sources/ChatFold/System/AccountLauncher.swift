import AppKit

@MainActor
final class AccountLauncher {
    enum Request {
        case add(ClientKind), choose, open(ClientApp, WeChatCopy?)
        case login(UUID), logout(UUID), delete(UUID)
        case create, update(WeChatCopy), remove(WeChatCopy)
    }

    let desk: Desk
    let copies: WeChatCopies
    private(set) var pending: Task<Void, Never>?
    var confirmDeletion = AccountDialogs.forget
    var confirmUnverified = AccountDialogs.leaveUnverified
    var readNickname: @Sendable (Instance) -> String? = { QQHeader.find($0)?.name }
    private static let launchLimit = Duration.seconds(20)
    private static let poll = Duration.milliseconds(200)

    init(_ desk: Desk, copies: WeChatCopies = .shared) {
        self.desk = desk
        self.copies = copies
    }

    func perform(_ request: Request) {
        guard !desk.quitting else { return }
        guard pending == nil else { return desk.inform("正在处理其他账号，请稍候") }
        pending = Task {
            defer {
                desk.accountActivity = nil
                pending = nil
                if !desk.quitting { desk.refresh() }
            }
            guard !desk.quitting else { return }
            desk.clearNotice()
            do { try await handle(request) }
            catch {
                if !desk.quitting { AccountDialogs.explain("未能完成账号操作", error.localizedDescription) }
            }
        }
    }

    private func handle(_ request: Request) async throws {
        switch request {
        case .add(let kind): try await add(kind)
        case .choose:
            if let app = try AccountDialogs.choose() {
                let managed = copies.list().first { $0.app == app }
                try await open(app, copy: managed)
            }
        case .open(let app, let copy): try await open(app, copy: copy)
        case .login(let id): try await login(id)
        case .logout(let id): await logout(id)
        case .delete(let id): await delete(id)
        case .create: try await create()
        case .update(let copy): try await update(copy)
        case .remove(let copy): try await remove(copy)
        }
    }

    private func add(_ kind: ClientKind) async throws {
        let originals = ClientCatalog.originalApps()
        let live = ClientCatalog.running()
        var action = AccountLaunch.choose(kind, originals: originals, running: live)
        if action == .missing {
            guard let chosen = try AccountDialogs.choose(kind), !desk.quitting else { return }
            action = AccountLaunch.choose(kind, originals: [chosen], running: ClientCatalog.running())
        }
        switch action {
        case .missing: throw LaunchIssue.changed
        case .open(let app):
            try await open(app)
            desk.inform("请在\(kind.name)中登录，已自动登录时可再次添加账号")
        case .add(let owner):
            desk.accountActivity = "正在检查\(kind.name)的多账号入口…"
            let result = await NativeLogin.request(owner)
            guard !desk.quitting else { return }
            desk.accountActivity = nil
            try await handleLogin(result, owner: owner)
        }
    }

    func handleLogin(_ result: NativeLogin.Outcome, owner: Instance, for row: Profile? = nil) async throws {
        let kind = owner.app.kind
        switch result {
        case .newInstance(let added):
            guard let row else { return desk.inform("已打开新的\(kind.name)客户端，请完成登录") }
            desk.assign(row.id, to: added)
            desk.inform("请在新打开的\(kind.name)中登录「\(row.title)」")
        case .windowOnly:
            desk.inform("请在\(kind.name)中查看登录窗口。同一进程的窗口共用一个侧栏项")
        case .absent where kind == .wechat:
            guard let row else { return try await create(fallback: true) }
            AccountDialogs.explain("这个微信正在登录另一个账号",
                                   "「\(row.title)」和它使用同一个应用。请先退出正在登录的账号，或通过「添加账号」创建分身。")
        case .absent:
            AccountDialogs.explain("未找到 QQ 多账号登录入口", "请在 QQ 中检查多账号登录选项，或更新 QQ 后重试。")
        case .permission:
            askPermission("打开登录窗口")
        case .disabled, .ambiguous, .unavailable:
            let detail = "请确认\(kind.name)已经登录且可以响应，也可直接使用客户端的多账号登录菜单。"
            AccountDialogs.explain("暂时无法使用多账号登录", detail)
        case .unconfirmed:
            AccountDialogs.explain("客户端响应超时", "登录请求可能已经送达，请先查看\(kind.name)是否出现了新窗口。")
        }
    }

    func askPermission(_ purpose: String) {
        let detail = "叠语需要通过客户端菜单\(purpose)。授权后请重试。"
        if AccountDialogs.confirm("允许叠语使用辅助功能？", detail, accept: "打开系统设置") { desk.action(.permission) }
    }

    @discardableResult
    func open(_ app: ClientApp, copy: WeChatCopy? = nil) async throws -> NSRunningApplication? {
        if let copy {
            guard copy.app == app else { throw CopyIssue.changed }
            desk.accountActivity = "正在校验\(app.displayName)…"
            try await Task.detached(priority: .userInitiated) { [copies] in
                try copies.validateForLaunch(copy)
            }.value
        } else if copies.contains(app.url) || ClientKind.copyID(Bundle(url: app.url)?.bundleIdentifier ?? "") != nil {
            throw CopyIssue.changed
        }
        guard !desk.quitting else { return nil }
        desk.accountActivity = "正在打开\(app.displayName)…"
        let process = try await ClientCatalog.open(app)
        guard let copy else { return process }
        guard process.bundleIdentifier == copy.identifier else { throw CopyIssue.changed }
        let deadline = ContinuousClock.now + Self.launchLimit
        while !process.isFinishedLaunching && !process.isTerminated && ContinuousClock.now < deadline {
            try await Task.sleep(for: Self.poll)
        }
        guard !process.isTerminated else { throw LaunchIssue.closed }
        if !process.isFinishedLaunching { desk.inform("分身仍在启动，请检查系统提示") }
        return process
    }

    private func wechat() throws -> ClientApp? {
        if let source = AccountLaunch.preferred(.wechat, in: ClientCatalog.originalApps()) { return source }
        return try AccountDialogs.choose(.wechat)
    }

    private func create(fallback: Bool = false) async throws {
        guard let source = try wechat(),
              AccountDialogs.create(from: source, fallback: fallback), !desk.quitting else { return }
        desk.accountActivity = "正在创建微信分身…"
        let reserved = Set(desk.preferences.roster.records.map(\.instance.app.url))
        let copy = try await Task.detached(priority: .userInitiated) { [copies] in
            try copies.install(from: source.url, reserving: reserved)
        }.value
        guard !desk.quitting else { return }
        try await open(copy.app, copy: copy)
    }

    private func update(_ copy: WeChatCopy) async throws {
        try copies.checkIdle(copy)
        guard let source = try wechat(), AccountDialogs.update(copy, from: source), !desk.quitting else { return }
        desk.accountActivity = "正在更新\(copy.app.displayName)…"
        let result = try await Task.detached(priority: .userInitiated) { [copies] in
            try copies.install(from: source.url, replacing: copy)
        }.value
        desk.inform("\(result.app.displayName) 已更新至 \(result.version)")
    }

    private func remove(_ copy: WeChatCopy) async throws {
        try copies.checkIdle(copy)
        guard AccountDialogs.remove(copy), !desk.quitting else { return }
        desk.accountActivity = "正在移到废纸篓…"
        try await Task.detached(priority: .userInitiated) { [copies] in try copies.remove(copy) }.value
        desk.inform("分身已移到废纸篓，本机数据已保留")
    }
}
