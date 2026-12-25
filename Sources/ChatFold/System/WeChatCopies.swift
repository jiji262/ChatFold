import AppKit

enum CopyIssue: LocalizedError {
    case unsafeFolder, changed, running, invalidSource, signing, invalidCopy, newerCopy, busy

    var errorDescription: String? {
        switch self {
        case .unsafeFolder: return "分身目录无法安全使用，请检查个人应用程序目录中的 ChatFold 文件夹。"
        case .changed: return "分身已移动或发生变化，请重新打开管理菜单。"
        case .running: return "请先完全退出这个微信分身，再进行操作。"
        case .invalidSource: return "请选择腾讯官方签名的微信原版。无法从其他副本或损坏的应用创建分身。"
        case .signing: return "本机无法为分身签名。请检查系统签名工具和磁盘空间。"
        case .invalidCopy: return "分身校验未通过。请检查原版微信，或从原版重新更新分身。"
        case .newerCopy: return "分身比所选原版更新。请先更新微信原版，以免降级。"
        case .busy: return "其他分身操作正在进行，请稍后重试。"
        }
    }
}

struct WeChatCopy: Equatable, Sendable {
    let app: ClientApp
    let id: UUID
    let version: String
    let build: String
    var identifier: String { ClientKind.copyPrefix + id.uuidString.lowercased() }
    var isRunning: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: identifier).contains { !$0.isTerminated }
    }
}

struct WeChatCopies: Sendable {
    static let shared = WeChatCopies(root: FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Applications/ChatFold", isDirectory: true))
    let root: URL

    func list() -> [WeChatCopy] {
        guard Self.realDirectory(root),
              let entries = try? FileManager.default.contentsOfDirectory(at: root,
                includingPropertiesForKeys: nil, options: .skipsHiddenFiles) else { return [] }
        return entries.compactMap(read).sorted {
            $0.app.displayName.localizedStandardCompare($1.app.displayName) == .orderedAscending
        }
    }

    // 序号对应的路径也是备注的关联依据。保留离线账号占用的路径，避免新分身继承备注。
    func nextNumber(reserving reserved: Set<URL>) -> Int {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        let used = Set(names).union(reserved.filter { contains($0) }.map(\.lastPathComponent))
        var number = 1
        while used.contains(Self.name(number)) { number += 1 }
        return number
    }

    func isCurrent(_ copy: WeChatCopy) -> Bool {
        Self.realDirectory(root) && read(copy.app.url) == copy
    }

    func remove(_ copy: WeChatCopy) throws {
        try withLock {
            try checkIdle(copy)
            try FileManager.default.trashItem(at: copy.app.url, resultingItemURL: nil)
        }
    }

    func checkIdle(_ copy: WeChatCopy) throws {
        guard isCurrent(copy) else { throw CopyIssue.changed }
        guard !copy.isRunning else { throw CopyIssue.running }
    }

    func contains(_ url: URL) -> Bool {
        url.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path
    }

    static func realDirectory(_ url: URL) -> Bool {
        let type = try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
        return type == .typeDirectory
    }

    static func name(_ number: Int) -> String { "微信分身 \(number).app" }

    private func read(_ url: URL) -> WeChatCopy? {
        let name = url.deletingPathExtension().lastPathComponent
        guard contains(url), let n = Int(name.dropFirst("微信分身 ".count)),
              n > 0, url.lastPathComponent == Self.name(n), let info = Self.metadata(url),
              info["CFBundleName"] as? String == name,
              let raw = info["ChatFoldCopyID"] as? String, let id = UUID(uuidString: raw),
              let version = info["CFBundleShortVersionString"] as? String,
              let build = info["CFBundleVersion"] as? String else { return nil }
        let app = ClientApp(kind: .wechat, url: url.standardizedFileURL)
        let copy = WeChatCopy(app: app, id: id, version: version, build: build)
        return info["CFBundleIdentifier"] as? String == copy.identifier ? copy : nil
    }

    // 安装或更新后同一路径的 Bundle 可能被系统缓存，直接读取磁盘上的元数据。
    static func metadata(_ url: URL) -> [String: Any]? {
        let contents = url.appendingPathComponent("Contents")
        let info = contents.appendingPathComponent("Info.plist")
        guard realDirectory(url), realDirectory(contents),
              let attributes = try? FileManager.default.attributesOfItem(atPath: info.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let data = try? Data(contentsOf: info),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              plist["CFBundlePackageType"] as? String == "APPL",
              plist["CFBundleExecutable"] as? String == "WeChat" else { return nil }
        return plist
    }
}
