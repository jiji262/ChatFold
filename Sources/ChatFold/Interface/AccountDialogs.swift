import AppKit
import UniformTypeIdentifiers

// 删除前需要向本人说明的情况。
struct RemovalNotice: Equatable {
    var running = false       // 客户端在运行，会先退出
    var unverified = false    // 读不到昵称，没能核对登录的是谁
    var maybeOnline = false   // 另一个没认出来的客户端可能就是它
    var copy = false          // 使用叠语创建的微信分身
}

@MainActor
enum AccountDialogs {
    static func choose(_ kind: ClientKind? = nil) throws -> ClientApp? {
        let dialog = NSOpenPanel()
        dialog.allowedContentTypes = [.applicationBundle]
        dialog.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        dialog.allowsMultipleSelection = false
        dialog.message = kind.map { "请选择\($0.name)原版应用" } ?? "选择要打开的微信或 QQ"
        dialog.prompt = kind == nil ? "打开" : "选择"
        NSApp.activate()
        guard dialog.runModal() == .OK, let url = dialog.url else { return nil }
        guard let app = ClientCatalog.recognize(url) else { throw LaunchIssue.unsupported }
        if let kind, app.kind != kind || !ClientCatalog.original(app) { throw LaunchIssue.unsupported }
        return app
    }

    static func create(from source: ClientApp, fallback: Bool) -> Bool {
        let title = fallback ? "未找到原生多开入口，创建微信分身？" : "创建微信分身？"
        let text = """
            叠语会在你的应用程序目录中复制微信并在本机重新签名。分身使用独立沙盒，不会复制聊天记录或登录信息。请在新窗口扫码登录。

            分身不具备腾讯原版签名，可能受系统或微信的使用限制，更新后可能需要重新授权或登录。请自行评估账号风险。

            来源  \(source.url.path)
            """
        return confirm(title, text, accept: "创建并打开")
    }

    static func update(_ copy: WeChatCopy, from source: ClientApp) -> Bool {
        let version = Bundle(url: source.url)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let text = """
            使用微信 \(version ?? "") 重新制作这个分身。应用会在本机重新签名，保留分身标识和数据目录，可能需要重新授权或登录。

            来源  \(source.url.path)
            """
        return confirm("更新「\(copy.app.displayName)」？", text, accept: "更新分身")
    }

    static func remove(_ copy: WeChatCopy) -> Bool {
        let message = """
            仅移走此分身的应用程序，保留本机数据。新建分身不会继承这些数据。如需恢复，请从废纸篓放回原处。

            \(copy.app.url.path)
            """
        return confirm("将「\(copy.app.displayName)」移到废纸篓？", message, accept: "移到废纸篓")
    }

    static func forget(_ row: Profile, _ notice: RemovalNotice) -> Bool {
        let kind = row.instance.app.kind.name
        let first = notice.running ? "会先退出这个\(kind)账号，再从列表移除" : "会从列表移除这个\(kind)账号"
        var details = ["\(first)，保存的备注和头像一并删除。以后使用需要重新添加。", "本机聊天记录不受影响。"]
        if notice.copy { details.append("分身应用也会保留，可在「管理应用分身」中移除。") }
        if notice.unverified { details.append(unverified(row)) }
        if notice.maybeOnline {
            details.append("有一个正在运行的\(kind)还没认出是哪个账号，可能就是它。这次删除不会退出那个\(kind)。")
        }
        return confirm("从列表删除「\(row.title)」？", details.joined(separator: "\n\n"),
                       accept: notice.running ? "退出并删除" : "删除")
    }

    static func leaveUnverified(_ row: Profile) -> Bool {
        confirm("退出「\(row.title)」？", unverified(row), accept: "仍然退出")
    }

    private static func unverified(_ row: Profile) -> String {
        "暂时读不到这个\(row.instance.app.kind.name)的昵称，无法核对登录的是不是「\(row.title)」。打开它的主窗口后再操作更稳妥。"
    }

    static func explain(_ title: String, _ detail: String) {
        let alert = make(title, detail)
        alert.addButton(withTitle: "知道了")
        alert.runModal()
    }

    static func confirm(_ title: String, _ detail: String, accept: String) -> Bool {
        let alert = make(title, detail)
        alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: accept)
        return alert.runModal() == .alertSecondButtonReturn
    }

    private static func make(_ title: String, _ detail: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.window.level = .modalPanel
        NSApp.activate()
        return alert
    }
}
