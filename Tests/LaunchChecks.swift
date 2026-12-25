import Foundation
#if !STANDALONE
@testable import ChatFold
#endif

extension Suite {
    func launchChoices() {
        sourceSelection()
        newInstances()
        let chat = instance("WeChat", 41)
        let copy = instance("WeChat2", 42)
        let qq = instance("QQ", 43)
        let installed = [chat.app, qq.app]
        expect(AccountLaunch.choose(.wechat, originals: installed, running: [qq, copy]) == .open(chat.app),
               "仅有外部副本正在运行时先打开原版")
        expect(AccountLaunch.choose(.qq, originals: installed, running: [qq, chat]) == .add(qq),
               "已运行的 QQ 应调用多账号登录")
        expect(AccountLaunch.choose(.wechat, originals: installed, running: [copy, chat]) == .add(chat),
               "微信多开只向原版发起")
        expect(AccountLaunch.choose(.wechat, originals: [qq.app], running: [copy]) == .missing,
               "没有原版时不能拿副本作为来源")
        expect(ClientKind.wechat.isOriginal("com.tencent.xinWeChat"), "识别微信原版标识")
        expect(!ClientKind.wechat.isOriginal("com.tencent.xinWeChat3"), "编号副本不可充当原版")
        expect(!ClientKind.wechat.isOriginal("net.maclub.wechat"), "外部微信副本不作为原版")
        expect(!ClientKind.qq.isOriginal("com.tencent.qq2"), "QQ 编号副本不作为原版")
        expect(ClientKind.qq.isLoginItem("多账号登录"), "支持当前版 QQ 的原生菜单")
        expect(ClientKind.wechat.isLoginItem("添加账号…"), "识别带省略号的微信登录入口")
        for title in ["发起会话", "退出账号", "切换账号", "账号与存储", "关闭多账号登录", ""] {
            expect(!ClientKind.wechat.isLoginItem(title) && !ClientKind.qq.isLoginItem(title),
                   "禁止误触菜单 \(title)")
        }
    }

    private func sourceSelection() {
        let backup = instance("Archive-WeChat", 51)
        let chat = instance("WeChat", 52)
        let copies = [backup.app, chat.app]
        expect(AccountLaunch.choose(.wechat, originals: copies, running: []) == .open(chat.app),
               "同一目录中的旧备份不会抢占标准微信路径")
        expect(AccountLaunch.choose(.wechat, originals: copies, running: [backup, chat]) == .add(chat),
               "同时运行多个原版时优先标准路径")
        expect(AccountLaunch.choose(.wechat, originals: copies, running: [backup]) == .add(backup) &&
               AccountLaunch.preferred(.wechat, in: copies) == chat.app,
               "仅旧备份在运行时可检查它的原生菜单，分身来源仍选标准路径")
        let others = [backup.app, instance("WeChat-old", 53).app]
        expect(AccountLaunch.choose(.wechat, originals: others, running: []) == .missing,
               "多个非标准原版不按文件名猜测来源")
        expect(AccountLaunch.choose(.wechat, originals: others, running: [backup]) == .add(backup),
               "仅有一个运行中的原版时可以明确目标")
    }

    private func newInstances() {
        let owner = instance("QQ", 70)
        let extra = instance("QQ", 71, 150)
        // 系统应用列表偶尔漏掉一直在运行的进程，它重新出现时不能当成新进程，更不能去关掉它。
        let sibling = instance("QQ", 73, 90)
        expect(AccountLaunch.started(after: 120, like: owner, in: [sibling, owner, extra]) == extra,
               "旧账号仍在运行且相同应用多了一个进程")
        expect(AccountLaunch.started(after: 120, like: owner, in: [owner, sibling]) == nil, "早已在运行的其他账号不是新进程")
        expect(AccountLaunch.started(after: 120, like: owner, in: [owner, instance("WeChat", 72, 150)]) == nil,
               "另一个客户端新增进程不算多开成功")
    }
}
