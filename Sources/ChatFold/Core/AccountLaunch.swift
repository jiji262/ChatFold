import Foundation

enum AccountLaunch: Equatable {
    case missing
    case open(ClientApp)
    case add(Instance)

    static func choose(_ kind: ClientKind, originals: [ClientApp], running: [Instance]) -> Self {
        let live = running.filter { $0.app.kind == kind && originals.contains($0.app) }
        let candidates = live.isEmpty ? originals : live.map(\.app)
        guard let app = preferred(kind, in: candidates) else { return .missing }
        if let owner = live.first(where: { $0.app == app }) { return .add(owner) }
        return .open(app)
    }

    // 保留原标识的备份也可能在应用程序目录。来源不明确时交给本人选择。
    static func preferred(_ kind: ClientKind, in originals: [ClientApp]) -> ClientApp? {
        let matches = Set(originals.filter { $0.kind == kind })
        if matches.count == 1 { return matches.first }
        let path = kind == .wechat ? "/Applications/WeChat.app" : "/Applications/QQ.app"
        return matches.first { $0.url.path == path }
    }

    // 系统的应用列表会短暂漏掉在线的其他账号。只有操作之后才启动的进程才是新进程。
    static func started(after time: TimeInterval, like owner: Instance, in running: [Instance]) -> Instance? {
        running.first { $0 != owner && $0.app == owner.app && $0.born > time }
    }
}

extension ClientKind {
    func isOriginal(_ identifier: String?) -> Bool {
        guard let id = identifier?.lowercased() else { return false }
        switch self {
        case .wechat: return id == "com.tencent.xinwechat" || id == "com.tencent.wechat"
        case .qq: return id == "com.tencent.qq"
        }
    }

    // 只匹配明确允许额外登录的菜单。切换账号可能先退出当前登录。
    func isLoginItem(_ title: String) -> Bool {
        let name = title.trimmingMenuEllipsis
        let common = ["多账号登录", "多帐号登录", "添加账号", "添加帐号", "登录新账号", "登录新帐号",
                      "多帳號登入", "新增帳號", "登入新帳號", "Add Account", "Log In to Another Account",
                      "Multi-Account Login", "Sign In to Another Account"]
        if common.contains(name) { return true }
        return self == .qq && ["新建QQ", "新建 QQ", "New QQ"].contains(name)
    }
}
