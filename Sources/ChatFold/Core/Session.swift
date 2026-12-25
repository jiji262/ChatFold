import Foundation

// 客户端在运行不等于账号已登录，它可能停在扫码或登录窗口。
enum Session: Equatable, Sendable {
    case active, login
}

enum SessionMenu: Sendable {
    case enabled, disabled, absent
}

struct SessionEvidence: Equatable, Sendable {
    var main = false          // 有聊天主窗口
    var narrow = false        // 有比主窗口窄的窗口
    var fixed = false         // 窄窗口不能调整大小
    var menu: SessionMenu?    // 登录后才可用的菜单项，读不到时为 nil
    var settled = false       // 进程已经启动了一段时间

    func judge(after last: Session?) -> Session? {
        if main { return .active }
        if narrow {
            if menu == .disabled || menu == .absent { return .login }
            // 有的版本登录前也显示完整菜单。还没见过主窗口时，以窄小的固定窗口为准。
            if fixed && last != .active { return .login }
        }
        if menu == .enabled { return .active }
        // 弹窗会让菜单临时变灰，没有看到登录窗口就不推翻之前的判断。
        if let last { return last }
        if menu == .disabled { return .login }
        return settled ? .active : nil
    }
}

extension ClientKind {
    // 只匹配会退回登录窗口的菜单。英文版 QQ 把「退出账号」叫做 Change Account。
    func isLogoutItem(_ title: String) -> Bool {
        let name = title.trimmingMenuEllipsis
        if ["退出账号", "退出帐号", "退出帳號", "退出登录", "Log Out"].contains(name) { return true }
        return self == .qq && name == "Change Account"
    }

    // 登录后才可用的菜单。微信的菜单栏没有退出账号，改看「锁定」。
    func isSessionItem(_ title: String) -> Bool {
        if isLogoutItem(title) { return true }
        return self == .wechat && ["锁定", "鎖定", "Lock"].contains(title.trimmingMenuEllipsis)
    }
}

extension String {
    var trimmingMenuEllipsis: String {
        trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "….")))
    }
}
