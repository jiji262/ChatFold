import Foundation

enum ClientKind: String, Codable {
    case wechat, qq

    static func match(_ identifier: String?, _ executable: String?) -> Self? {
        guard let identifier, let executable else { return nil }
        if copyID(identifier) != nil { return executable == "WeChat" ? .wechat : nil }
        let base = identifier.lowercased().trimmingSuffixDigits
        switch (base, executable.lowercased()) {
        case ("com.tencent.xinwechat", "wechat"), ("net.maclub.wechat", "wechat"),
             ("com.tencent.wechat", "wechat"): return .wechat
        case ("com.tencent.qq", "qq"): return .qq
        default: return nil
        }
    }

    static let copyPrefix = "dev.chatfold.wechat."

    static func copyID(_ identifier: String) -> UUID? {
        guard identifier.hasPrefix(copyPrefix) else { return nil }
        return UUID(uuidString: String(identifier.dropFirst(copyPrefix.count)))
    }

    var name: String { self == .wechat ? "微信" : "QQ" }
}

private extension String {
    var trimmingSuffixDigits: String {
        var head = self[...]
        while let last = head.last, last.isASCII && last.isNumber { head.removeLast() }
        return String(head)
    }
}

struct ClientApp: Hashable, Codable {
    let kind: ClientKind
    let url: URL
    var displayName: String { url.deletingPathExtension().lastPathComponent }
}

struct Instance: Hashable, Codable {
    let app: ClientApp
    let pid: Int32
    let born: TimeInterval

    // 进程归到别的账号后，原账号只留下应用路径，不再指向任何进程。
    var vacated: Instance { Instance(app: app, pid: 0, born: 0) }
}
