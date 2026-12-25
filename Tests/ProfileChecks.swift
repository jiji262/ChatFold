import Foundation
#if !STANDALONE
@testable import ChatFold
#endif

extension Suite {
    func profileLayouts() {
        let settings = [
            CardLine("账号", CGRect(x: 44, y: 32, width: 56, height: 32)),
            CardLine("青山", CGRect(x: 132, y: 118, width: 60, height: 30)),
            CardLine("sample_me", CGRect(x: 132, y: 154, width: 126, height: 24))
        ]
        let crop = CGSize(width: 680, height: 220)
        let result = CardLayout.locate(settings, size: crop, kind: .wechat)
        expect(result?.name == "青山", "微信设置页选昵称行，不把账号当作名字")
        expect(result?.portrait == CGRect(x: 48, y: 116, width: 72, height: 72), "按屏幕缩放比例定位头像")
        expect(CardLayout.locate(settings, size: crop, kind: .qq) == nil, "微信截图不能导给 QQ")
        let invalid = Array(settings.dropFirst())
        expect(CardLayout.locate(invalid, size: crop, kind: .wechat) == nil, "缺少账号页标志时不截取头像")
        let qq = [
            CardLine("飞鸟", CGRect(x: 112, y: 40, width: 58, height: 24)),
            CardLine("QQ号：12345678", CGRect(x: 112, y: 76, width: 140, height: 18)),
            CardLine("编辑资料", CGRect(x: 112, y: 167, width: 100, height: 20))
        ]
        let size = CGSize(width: 420, height: 320)
        let card = CardLayout.locate(qq, size: size, kind: .qq)
        expect(card?.name == "飞鸟" && card?.portrait?.midX ?? 420 < 112, "从资料卡识别账号行上方的昵称及左侧头像")
        expect(CardLayout.locate(qq, size: size, kind: .wechat) == nil, "拒绝导入其他客户端的资料卡")
        expect(CardLayout.locate(qq + qq, size: size, kind: .qq) == nil, "多张卡片不猜所属账号")
        let broken = [CardLine("13:00", qq[0].box), qq[1]]
        expect(CardLayout.locate(broken, size: size, kind: .qq) == nil, "时间和账号行无法认作昵称")
        let wechat = [qq[0], CardLine("微信号: sample_user", qq[1].box)]
        expect(CardLayout.locate(wechat, size: size, kind: .wechat)?.name == "飞鸟", "兼容微信个人名片截图")
    }
}
