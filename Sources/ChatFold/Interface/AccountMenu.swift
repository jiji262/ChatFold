import AppKit

extension AccountLauncher {
    func menu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        if let activity = desk.accountActivity {
            menu.addItem(.sectionHeader(title: activity))
        }
        let managed = copies.list()
        let apps = ClientCatalog.installed(copies: managed)
        for kind in [ClientKind.wechat, .qq] {
            let name = kind == .wechat ? "添加微信账号" : "添加 QQ 账号"
            let entry = menu.item(name) { [weak self] in self?.perform(.add(kind)) }
            entry.isEnabled = pending == nil
            if let app = apps.first(where: { $0.kind == kind && ClientCatalog.original($0) }) {
                entry.image = icon(app)
            } else {
                entry.image = NSImage(systemSymbolName: "person.badge.plus", accessibilityDescription: nil)
            }
        }
        menu.addItem(.separator())
        menu.section("打开已有客户端", existing(apps, managed: managed))
        menu.section("管理应用分身", management(managed))
        return menu
    }

    private func existing(_ apps: [ClientApp], managed: [WeChatCopy]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for app in apps {
            let copy = managed.first { $0.app == app }
            let name = copy == nil && app.kind == .wechat ? "微信 · \(app.displayName)" : display(app)
            let entry = menu.item(name) { [weak self] in self?.perform(.open(app, copy)) }
            entry.toolTip = app.url.path
            entry.image = icon(app)
            entry.isEnabled = pending == nil
        }
        if !apps.isEmpty { menu.addItem(.separator()) }
        menu.item("选择微信或 QQ…") { [weak self] in self?.perform(.choose) }.isEnabled = pending == nil
        return menu
    }

    private func management(_ managed: [WeChatCopy]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.item("创建微信分身…") { [weak self] in self?.perform(.create) }.isEnabled = pending == nil
        menu.addItem(.separator())
        let heading = managed.isEmpty ? "尚未通过叠语创建分身" : "由叠语创建的微信分身"
        menu.addItem(.sectionHeader(title: heading))
        for copy in managed {
            let state = copy.isRunning ? "运行中" : copy.version
            menu.section("\(display(copy.app)) · \(state)", actions(copy))
        }
        return menu
    }

    private func actions(_ copy: WeChatCopy) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(.sectionHeader(title: "微信 \(copy.version)（\(copy.build)）"))
        menu.item("打开分身") { [weak self] in self?.perform(.open(copy.app, copy)) }.isEnabled = pending == nil
        menu.item("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([copy.app.url]) }
        menu.addItem(.separator())
        let canChange = pending == nil && !copy.isRunning
        if copy.isRunning { menu.addItem(.sectionHeader(title: "退出此分身后可更新或移除")) }
        menu.item("从原版更新…") { [weak self] in self?.perform(.update(copy)) }.isEnabled = canChange
        menu.item("移到废纸篓…") { [weak self] in self?.perform(.remove(copy)) }.isEnabled = canChange
        return menu
    }

    private func display(_ app: ClientApp) -> String {
        guard app.kind == .wechat,
              let name = desk.preferences.roster.records.first(where: {
                  $0.instance.app == app && !$0.ambiguous && !$0.alias.isEmpty
              })?.alias else { return app.displayName }
        return "\(name) · \(app.displayName)"
    }

    private func icon(_ app: ClientApp) -> NSImage {
        let image = NSWorkspace.shared.icon(forFile: app.url.path)
        image.size = NSSize(width: 18, height: 18)
        return image
    }
}
