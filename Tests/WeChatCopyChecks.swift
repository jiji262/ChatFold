#if !CORE_ONLY
import AppKit
#if !STANDALONE
@testable import ChatFold
#endif

extension Suite {
    func copyOwnership() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let root = directory.appendingPathComponent("ChatFold", isDirectory: true)
        let copies = WeChatCopies(root: root)
        do {
            let id = UUID()
            let own = root.appendingPathComponent("微信分身 1.app", isDirectory: true)
            try writeApp(own, id: id)
            let other = directory.appendingPathComponent("微信分身 2.app", isDirectory: true)
            try writeApp(other, id: UUID())
            let link = root.appendingPathComponent(other.lastPathComponent)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: other)
            let original = root.appendingPathComponent("微信分身 3.app")
            try writeApp(original, id: nil)
            try rejectUnsignedSource(original, store: copies)
            let found = copies.list()
            expect(found.map(\.app.url) == [own] && found.first?.id == id,
                   "仅列出受管目录内有专属标识的副本，排除原版与软链接")
            expect(found.first?.version == "4.2.1", "管理菜单显示版本")
            expect(copies.nextNumber(reserving: [root.appendingPathComponent("微信分身 4.app")]) == 5,
                   "已有文件、软链接和保留备注的离线账号不被覆盖")
            let duplicate = root.appendingPathComponent("微信分身 5.app", isDirectory: true)
            try FileManager.default.copyItem(at: own, to: duplicate)
            expect(copies.list().map(\.app.url) == [own], "手动复制并改名的包不能与分身复用同一数据容器")
            let alias = directory.appendingPathComponent("Alias")
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: root)
            expect(WeChatCopies(root: alias).list().isEmpty, "拒绝链接到其他目录的管理目录")
            try checkStaleCopy(copies, url: own)
        } catch { expect(false, "检查分身归属失败 \(error)") }
    }

    private func rejectUnsignedSource(_ url: URL, store: WeChatCopies) throws {
        let before = try FileManager.default.contentsOfDirectory(atPath: store.root.path).sorted()
        do {
            _ = try store.install(from: url)
            expect(false, "不能信任伪造微信标识的未签名程序包")
        } catch CopyIssue.invalidSource {
            let after = try FileManager.default.contentsOfDirectory(atPath: store.root.path).sorted()
            expect(before == after, "签名不可信时不安装、不留下半成品")
        }
    }

    private func checkStaleCopy(_ copies: WeChatCopies, url: URL) throws {
        guard let old = copies.list().first else { return expect(false, "找到待检查的分身") }
        let newID = UUID()
        try writeApp(url, id: newID)
        expect(!copies.isCurrent(old), "菜单打开后分身被替换时拒绝旧操作")
        expect(copies.list().first?.id == newID, "同路径更换分身后不使用过期的 Bundle 缓存")
        do {
            try copies.remove(old)
            expect(false, "禁止按旧菜单移走其他应用")
        } catch {
            expect(copies.list().first?.id == newID, "删除失败保留目标目录")
        }
    }

    private func writeApp(_ url: URL, id: UUID?) throws {
        let contents = url.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        var values = ["CFBundleIdentifier": "com.tencent.xinWeChat", "CFBundleExecutable": "WeChat",
                      "CFBundlePackageType": "APPL", "CFBundleShortVersionString": "4.2.1",
                      "CFBundleVersion": "270692"]
        if let id {
            values["CFBundleName"] = url.deletingPathExtension().lastPathComponent
            values["CFBundleIdentifier"] = ClientKind.copyPrefix + id.uuidString.lowercased()
            values["ChatFoldCopyID"] = id.uuidString
        }
        let data = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
    }
}
#endif
