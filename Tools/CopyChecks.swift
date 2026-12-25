import AppKit

// 传入腾讯原版微信路径，在独立临时目录检验创建、校验、更新。不会启动微信。
@main
enum CopyChecks {
    static func main() throws {
        guard let path = CommandLine.arguments.dropFirst().first else { throw CopyIssue.invalidSource }
        let source = URL(fileURLWithPath: path, isDirectory: true)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = WeChatCopies(root: root)
        let original = source.appendingPathComponent("Contents/Info.plist")
        let before = try Data(contentsOf: original)
        let first = try store.install(from: source)
        let second = try store.install(from: source)
        guard first.id != second.id, first.app != second.app, store.list() == [first, second] else {
            throw CopyIssue.changed
        }
        try store.validateForLaunch(first)
        try store.validateForLaunch(second)
        print("通过 · 两份副本独立标识、签名和沙盒权限")
        try rejectCopySource(store, copy: first)
        let updated = try store.install(from: source, replacing: first)
        try store.validateForLaunch(updated)
        guard updated.id == first.id, updated.app == first.app, store.isCurrent(second),
              try Data(contentsOf: original) == before else { throw CopyIssue.changed }
        print("通过 · 更新保留标识与路径，原版及另一个副本不变")
        let info = updated.app.url.appendingPathComponent("Contents/Info.plist")
        try (Data(contentsOf: info) + Data(" ".utf8)).write(to: info, options: .atomic)
        do {
            try store.validateForLaunch(updated)
        } catch {
            guard try FileManager.default.contentsOfDirectory(atPath: root.path).count == 2 else {
                throw CopyIssue.unsafeFolder
            }
            print("通过 · 拒绝启动损坏副本，操作后无临时文件残留")
            return
        }
        throw CopyIssue.invalidCopy
    }

    static func rejectCopySource(_ store: WeChatCopies, copy: WeChatCopy) throws {
        do {
            _ = try store.install(from: copy.app.url, replacing: copy)
        } catch CopyIssue.invalidSource {
            try store.validateForLaunch(copy)
            print("通过 · 拒绝使用副本更新，原分身仍有效")
            return
        }
        throw CopyIssue.invalidSource
    }
}
