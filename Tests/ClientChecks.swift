import Foundation
#if !STANDALONE
@testable import ChatFold
#endif

extension Suite {
    func recognition() {
        expect(ClientKind.match("com.tencent.xinWeChat", "WeChat") == .wechat, "识别微信")
        expect(ClientKind.match("net.maclub.wechat", "WeChat") == .wechat, "识别微信副本")
        expect(ClientKind.match("com.tencent.xinWeChat3", "WeChat") == .wechat, "识别编号副本")
        expect(ClientKind.match("com.tencent.qq", "QQ") == .qq, "识别 QQ")
        expect(ClientKind.match("com.tencent.qqmusic", "QQ") == nil, "排除音乐客户端")
        expect(ClientKind.match("com.tencent.qq", "QQ Helper") == nil, "排除辅助进程")
        expect(ClientKind.match("com.example.WeChat", "WeChat") == nil, "排除不匹配的应用")
        expect(ClientKind.match(nil, "WeChat") == nil, "排除无标识应用")
        let identifier = "dev.chatfold.wechat.1fcb6df0-e3ce-4982-8575-545abc777232"
        expect(ClientKind.match(identifier, "WeChat") == .wechat, "识别叠语创建的独立微信")
        expect(ClientKind.match(identifier, "WeChatHelper") == nil, "分身辅助进程不能挂到侧栏")
        expect(ClientKind.match(identifier + "9", "WeChat") == nil, "分身标识须完整匹配")
        expect(ClientKind.match("dev.chatfold.wechat.1", "WeChat") == nil, "排除任意同前缀应用")
    }
}
