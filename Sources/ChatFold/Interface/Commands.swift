// 系统 AX 的授权选项常量在 SDK 中声明为可变的 C 全局变量。
@preconcurrency import ApplicationServices
import AppKit
import Combine
import ServiceManagement

@MainActor
private final class ActionItem: NSMenuItem {
    private let run: () -> Void

    init(_ name: String, action: @escaping () -> Void) {
        run = action
        super.init(title: name, action: #selector(invoke), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("仅以代码创建菜单") }
    @objc private func invoke() { run() }
}

@MainActor extension NSMenu {
    @discardableResult
    func item(_ name: String, checked: Bool = false, run: @escaping () -> Void) -> NSMenuItem {
        let entry = ActionItem(name, action: run)
        entry.state = checked ? .on : .off
        addItem(entry)
        return entry
    }

    func section(_ name: String, _ menu: NSMenu) {
        let parent = NSMenuItem(title: name, action: nil, keyEquivalent: "")
        parent.submenu = menu
        addItem(parent)
    }

    func popup() { popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil) }
}

@MainActor
final class Commands: NSObject {
    private let desk: Desk
    private let panel: PanelHost
    let launcher: AccountLauncher
    private let editor = ProfileEditor()
    private let shortcuts = Shortcuts()
    private var status: NSStatusItem?
    private var unreadUpdates: AnyCancellable?

    init(_ desk: Desk, panel: PanelHost) {
        self.desk = desk
        self.panel = panel
        launcher = AccountLauncher(desk)
        super.init()
        desk.action = { [weak self] event in self?.handle(event) }
        shortcuts.pressed = { [weak self] shortcut in self?.pressed(shortcut) }
    }

    func start() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "bubble.left.and.bubble.right", accessibilityDescription: "叠语")
        item.button?.image?.isTemplate = true
        let dot = item.button.map { UnreadDot(on: $0) }
        item.button?.target = self
        item.button?.action = #selector(statusTapped)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        status = item
        unreadUpdates = desk.$unread.map { Unread.total($0.values) }.removeDuplicates()
            .sink { label in
                NSApp.dockTile.badgeLabel = label
                NSApp.dockTile.display()
                dot?.update(label)
            }
        if desk.preferences.hotkeys && !shortcuts.enable() { desk.inform("快捷键已被占用，可在设置中重试") }
        updateAppearance()
    }

    func stop() {
        unreadUpdates = nil
        NSApp.dockTile.badgeLabel = nil
        shortcuts.disable()
        if let status { NSStatusBar.system.removeStatusItem(status); self.status = nil }
    }

    @objc private func statusTapped() {
        if NSApp.currentEvent?.type == .rightMouseUp { settings().popup() }
        else { panel.toggle() }
    }

    private func pressed(_ shortcut: Shortcut) {
        switch shortcut {
        case .toggle: panel.toggle()
        case .previous: panel.show(); desk.cycle(-1)
        case .next: panel.show(); desk.cycle(1)
        }
    }

    private func handle(_ event: DeskAction) {
        switch event {
        case .close: panel.close()
        case .settings: settings().popup()
        case .launch: launcher.menu().popup()
        case .add(let kind): launcher.perform(.add(kind))
        case .permission: requestPermission()
        case .showInFinder: NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        case .edit(let id):
            if let profile = desk.profiles.first(where: { $0.id == id }) { editor.present(profile, desk: desk) }
        case .options(let id):
            if let profile = desk.rows.first(where: { $0.id == id }) { options(profile).popup() }
        case .login(let id): launcher.perform(.login(id))
        case .logout(let id): launcher.perform(.logout(id))
        case .delete(let id): launcher.perform(.delete(id))
        }
    }

    private func requestPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if AXIsProcessTrustedWithOptions([key: true] as CFDictionary) { desk.refresh(); return }
        let location = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        if let url = URL(string: location) { NSWorkspace.shared.open(url) }
    }

    private func updateAppearance() {
        switch desk.preferences.appearance {
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        case .system: NSApp.appearance = nil
        }
    }

    func options(_ row: Profile) -> NSMenu {
        let menu = NSMenu()
        let client = row.instance
        let status = desk.status(of: row)
        if desk.live.contains(client) {
            menu.addItem(.sectionHeader(title: "\(client.app.displayName) · PID \(client.pid)"))
            menu.item("头像与昵称…") { [editor, desk] in editor.present(row, desk: desk) }
            reorder(row, in: menu)
            windowOptions(row, in: menu)
        } else {
            let state = status == .unidentified ? "可能已登录" : "未登录"
            menu.addItem(.sectionHeader(title: "\(client.app.displayName) · \(state)"))
            menu.item("登录") { [desk] in desk.open(row) }
            reorder(row, in: menu)
        }
        menu.addItem(.separator())
        if [.active, .checking, .running].contains(status) {
            menu.item("退出登录") { [desk] in desk.action(.logout(row.id)) }
        }
        menu.item("从列表删除…") { [desk] in desk.action(.delete(row.id)) }
        return menu
    }

    private func reorder(_ row: Profile, in menu: NSMenu) {
        let items = desk.rows
        guard let index = items.firstIndex(where: { $0.id == row.id }) else { return }
        if index > 0 {
            menu.item("移到首位") { [desk] in desk.reorder(row.id, to: items[0].id) }
            menu.item("上移") { [desk] in desk.reorder(row.id, to: items[index - 1].id) }
        }
        if index + 1 < items.count {
            menu.item("下移") { [desk] in desk.reorder(row.id, to: items[index + 1].id) }
        }
    }

    private func windowOptions(_ row: Profile, in menu: NSMenu) {
        let client = row.instance
        let saved = desk.saved(for: row)
        if !saved.isEmpty && !row.customized {
            let archive = NSMenu()
            for old in saved {
                archive.item(old.title) { [desk] in desk.recover(old.id, for: row.id) }
            }
            menu.section("使用已存标识", archive)
        }
        menu.addItem(.separator())
        menu.item("仅唤起客户端") { [desk] in desk.activateOnly(client) }
        if let choices = desk.choices[client], choices.count > 1 || desk.preferredWindow(client) == nil {
            let windows = NSMenu()
            for target in choices where target.canDock {
                windows.item(target.displayTitle) { [desk] in desk.select(client, specific: target) }
            }
            if !windows.items.isEmpty { menu.section("指定贴合窗口", windows) }
        }
        if desk.attached.contains(client) {
            menu.item("解除贴合并还原") { [desk] in desk.detach(client) }
        }
    }

    func settings() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(.sectionHeader(title: "叠语  ChatFold"))
        menu.item("显示或隐藏侧栏    \(Shortcut.toggle.label)") { [panel] in panel.toggle() }
        if !desk.trusted {
            menu.item("设置辅助功能权限…") { [desk, panel] in desk.showWelcome(); panel.show() }
        }
        menu.section("添加账号", launcher.menu())
        menu.section("外观", appearanceMenu())
        menu.addItem(.separator())
        menu.item("侧栏置顶", checked: desk.preferences.sidebarPinned) { [desk, panel, editor] in
            panel.togglePinning()
            editor.setPinned(desk.preferences.sidebarPinned)
        }
        menu.item("自动吸附聊天窗口", checked: desk.preferences.automaticallyDocks) { [desk] in
            desk.change { $0.autoDock = !$0.automaticallyDocks }
            desk.refresh()
        }
        menu.item("切换时最小化上一个窗口", checked: desk.preferences.minimizePrevious) { [desk] in
            desk.change { $0.minimizePrevious.toggle() }
        }
        menu.item("显示未读数", checked: desk.preferences.showsUnread) { [desk] in
            desk.toggleBadges()
        }.toolTip = "同时控制侧栏数字、叠语程序坞角标和菜单栏红点，仅统计能对应到账号的未读数"
        if desk.nextUnread != nil {
            menu.item("切换到未读窗口") { [desk, panel] in panel.show(); desk.openUnread() }
        }
        menu.section("全局快捷键", shortcutsMenu())
        let login = SMAppService.mainApp.status
        let title = login == .requiresApproval ? "在系统设置中允许登录项…" : "登录时启动"
        menu.item(title, checked: login == .enabled) { [weak self] in self?.toggleLogin() }
        menu.addItem(.separator())
        menu.item("还原所有窗口") { [desk] in
            Task {
                let failures = await desk.restoreAll()
                desk.inform(failures == 0 ? "已还原所有窗口" : "有 \(failures) 个窗口未能还原")
            }
        }.isEnabled = !desk.attached.isEmpty && !desk.busy
        menu.item("退出并还原窗口") { NSApp.terminate(nil) }
        menu.autoenablesItems = false
        return menu
    }

    private func appearanceMenu() -> NSMenu {
        let menu = NSMenu()
        for option in Appearance.allCases {
            menu.item(option.rawValue, checked: desk.preferences.appearance == option) { [weak self] in
                self?.desk.change { $0.appearance = option }
                self?.updateAppearance()
            }
        }
        return menu
    }

    private func shortcutsMenu() -> NSMenu {
        let menu = NSMenu()
        menu.item("启用全局快捷键", checked: shortcuts.active) { [weak self] in self?.toggleKeys() }
        menu.addItem(.separator())
        menu.item("上一个窗口    \(Shortcut.previous.label)") { [weak self] in self?.pressed(.previous) }
        menu.item("下一个窗口    \(Shortcut.next.label)") { [weak self] in self?.pressed(.next) }
        return menu
    }

    private func toggleKeys() {
        if shortcuts.active { shortcuts.disable() }
        else if !shortcuts.enable() { return desk.inform("快捷键被占用，请关闭冲突的快捷键后重试") }
        desk.change { $0.hotkeys = shortcuts.active }
    }

    private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try service.register()
            }
        } catch { desk.inform("无法更改登录项，请将叠语放入应用程序目录后重试") }
    }
}
