import Foundation

enum WeChatCopySigning {
    private static let official = """
        anchor apple generic and (identifier "com.tencent.xinWeChat" or identifier "com.tencent.wechat") \
        and (certificate leaf[subject.OU] = "5A4RE8SF68" or certificate leaf[subject.OU] = "88L2Q4487U")
        """
    private static let sandbox = "com.apple.security.app-sandbox"
    private static let network = "com.apple.security.network.client"
    private static let groups = "com.apple.security.application-groups"
    // 只继承原版已有的普通沙盒能力，绝不继承应用组、钥匙串组或腾讯身份。
    private static let allowed: Set<String> = [
        sandbox, network, "com.apple.security.network.server", "com.apple.security.cs.allow-jit",
        "com.apple.security.device.audio-input", "com.apple.security.device.camera",
        "com.apple.security.files.bookmarks.app-scope", "com.apple.security.files.downloads.read-write",
        "com.apple.security.files.user-selected.read-write", "com.apple.security.print"
    ]

    static func verifySource(_ source: URL) throws {
        guard source.isFileURL, source.pathExtension.lowercased() == "app",
              let plist = WeChatCopies.metadata(source),
              ClientKind.wechat.isOriginal(plist["CFBundleIdentifier"] as? String) else {
            throw CopyIssue.invalidSource
        }
        try verify(source, requirement: official, issue: .invalidSource)
    }

    static func prepare(_ staged: URL, id: UUID) throws {
        // 复制过程中原版也可能正在更新，修改前再次验证整份副本。
        try verifySource(staged)
        let rights = try entitlements(staged, issue: .invalidSource)
        var limited = rights.filter { allowed.contains($0.key) && $0.value as? Bool == true }
        // 微信的沙盒辅助进程通过以自身标识开头的 Mach 服务通信。每个分身独占一个组。
        limited[groups] = [ClientKind.copyPrefix + id.uuidString.lowercased()]
        let file = staged.deletingLastPathComponent().appendingPathComponent("Sandbox.plist")
        try write(limited, to: file)
        try customize(staged, id: id)
        // 本地临时签名没有 Team ID，嵌套框架和辅助进程保持腾讯原签名。
        _ = try run(["--force", "--sign", "-", "--entitlements", file.path,
                     staged.path], issue: .signing)
        try verifyCopy(staged, id: id)
    }

    static func verifyCopy(_ url: URL, id: UUID) throws {
        let identifier = ClientKind.copyPrefix + id.uuidString.lowercased()
        try verify(url, requirement: "identifier \"\(identifier)\"", issue: .invalidCopy)
        let rights = try entitlements(url, issue: .invalidCopy)
        guard Set(rights.keys).subtracting([groups]).isSubset(of: allowed),
              rights[groups] as? [String] == [identifier] else { throw CopyIssue.invalidCopy }
    }

    private static func customize(_ app: URL, id: UUID) throws {
        guard var info = WeChatCopies.metadata(app) else { throw CopyIssue.invalidSource }
        info["CFBundleIdentifier"] = ClientKind.copyPrefix + id.uuidString.lowercased()
        info["ChatFoldCopyID"] = id.uuidString
        let name = app.deletingPathExtension().lastPathComponent
        info["CFBundleName"] = name
        info["CFBundleDisplayName"] = name
        // 避免注册原版的链接、文件类型及共享扩展。只操作私有暂存区内的新副本。
        for key in ["CFBundleURLTypes", "CFBundleDocumentTypes", "NSUserActivityTypes", "TeamIdentifier"] {
            info.removeValue(forKey: key)
        }
        info["SUEnableAutomaticChecks"] = false
        info["SUAllowsAutomaticUpdates"] = false
        let extensions = app.appendingPathComponent("Contents/PlugIns")
        if FileManager.default.fileExists(atPath: extensions.path) {
            try FileManager.default.removeItem(at: extensions)
        }
        try write(info, to: app.appendingPathComponent("Contents/Info.plist"))
    }

    private static func write(_ plist: [String: Any], to url: URL) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: url, options: .atomic)
    }

    private static func entitlements(_ url: URL, issue: CopyIssue) throws -> [String: Any] {
        let data = try run(["--display", "--entitlements", "-", "--xml", url.path], issue: issue)
        guard let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              values[sandbox] as? Bool == true, values[network] as? Bool == true else { throw issue }
        return values
    }

    private static func verify(_ url: URL, requirement: String, issue: CopyIssue) throws {
        _ = try run(["--verify", "--strict", "--deep", "--all-architectures", "-R=\(requirement)", url.path],
                    issue: issue)
    }

    private static func run(_ arguments: [String], issue: CopyIssue) throws -> Data {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        task.arguments = arguments
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        task.standardInput = FileHandle.nullDevice
        do { try task.run() } catch { throw CopyIssue.signing }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationReason == .exit, task.terminationStatus == 0 else { throw issue }
        return data
    }
}
