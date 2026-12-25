import Foundation
#if !STANDALONE
@testable import ChatFold
#endif

extension Suite {
    func sessionStates() {
        let main = SessionEvidence(main: true)
        expect(main.judge(after: nil) == .active && main.judge(after: .login) == .active, "出现聊天主窗口即为已登录")
        // 微信 4.2.1 登录窗口的实测特征：280 × 380，不能调整大小，「锁定」菜单不可用。
        let scan = SessionEvidence(narrow: true, fixed: true, menu: .disabled)
        expect(scan.judge(after: nil) == .login, "停在扫码窗口的客户端不算已登录")
        expect(scan.judge(after: .active) == .login, "在客户端里退出账号后改为未登录")
        let full = SessionEvidence(narrow: true, fixed: true, menu: .enabled, settled: true)
        expect(full.judge(after: nil) == .login, "登录前也显示完整菜单的版本，以窄小的固定窗口为准")
        expect(full.judge(after: .active) == .active, "主窗口关闭后弹出的小窗口不改变已登录状态")
        let classic = SessionEvidence(narrow: true, menu: .enabled)
        expect(classic.judge(after: nil) == .active, "可调整的窄主面板不当作登录窗口")
        let unreadable = SessionEvidence(narrow: true, fixed: true)
        expect(unreadable.judge(after: .active) == .active, "菜单暂时读不到时沿用上次状态")
        backgroundStates()
    }

    private func backgroundStates() {
        let hidden = SessionEvidence(settled: true)
        expect(hidden.judge(after: .active) == .active, "关掉主窗口留在后台仍是已登录")
        expect(hidden.judge(after: .login) == .login, "关掉登录窗口不会变成已登录")
        expect(hidden.judge(after: nil) == .active, "运行很久且没有登录窗口时按已登录处理")
        expect(SessionEvidence().judge(after: nil) == nil, "刚启动、还没有窗口时不下结论")
        expect(SessionEvidence(menu: .enabled).judge(after: .login) == .active, "登录后直接进后台也能识别")
        expect(SessionEvidence(menu: .disabled, settled: true).judge(after: nil) == .login,
               "没有窗口但登录后的菜单不可用，仍是未登录")
        expect(SessionEvidence(menu: .disabled).judge(after: .active) == .active, "弹窗让菜单临时变灰时不误判为退出")
    }

    func logoutMenus() {
        expect(ClientKind.qq.isLogoutItem("退出账号") && ClientKind.qq.isLogoutItem("Change Account"),
               "识别 QQ 自带的退出账号菜单")
        expect(!ClientKind.wechat.isLogoutItem("Change Account"), "英文版切换账号只在 QQ 中等于退出")
        for title in ["退出QQ", "退出微信", "退出并保留窗口", "切换账号", "多账号登录", "锁定", "账号与存储", ""] {
            expect(!ClientKind.wechat.isLogoutItem(title) && !ClientKind.qq.isLogoutItem(title),
                   "退出登录时禁止误触菜单 \(title)")
        }
        expect(ClientKind.wechat.isSessionItem("锁定") && ClientKind.qq.isSessionItem("退出账号"), "登录后才可用的菜单")
        expect(!ClientKind.qq.isSessionItem("设置…") && !ClientKind.wechat.isSessionItem("设置"), "登录前也可用的菜单不作依据")
    }
}
