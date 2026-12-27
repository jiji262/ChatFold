import AppKit
import SwiftUI

// 只渲染本项目的视图，用虚构的实例和独立设置，绝不截取桌面。
@main
@MainActor
enum RenderChecks {
    static var failures = 0
    enum Failure: Error { case emptyView, render }
    static let root = URL(fileURLWithPath: ".build/previews", isDirectory: true)

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.applicationIconImage = NSImage(contentsOfFile: ".build/ChatFold.icns")
        app.finishLaunching()
        runChecks {
            do { try await run() }
            catch { print("失败 · 检查中断 \(error)"); failures += 1 }
            return failures > 0 ? 1 : 0
        }
    }

    private static func run() async throws {
        // 先查询测试进程自身，使 SwiftUI 生成可访问性节点。
        _ = AXUIElementCreateApplication(getpid()).read(kAXWindowsAttribute)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let sample = PreferencesFile(url: root.appendingPathComponent("\(UUID()).json"))
        defer { try? FileManager.default.removeItem(at: sample.url) }
        let desk = Desk(storage: sample, trusted: false)
        let wide = CGSize(width: DockLayout.wide, height: PanelHost.initialHeight)
        try take(desk, "welcome", size: PanelHost.welcomeSize)
        desk.setTrust(true)
        try take(desk, "empty", size: wide)
        try await sidebarShortcuts()
        accountMenu(desk)
        try await fill(desk)
        try take(desk, "sidebar", size: wide)
        try take(desk, "night", size: wide)
        desk.toggleRail()
        try take(desk, "compact", size: CGSize(width: DockLayout.narrow, height: wide.height))
        desk.toggleRail()
        accountSuggestions(desk)
        try deferredMatches()
        try await recognizeCard(desk)
        dragReturns()
        try pinning()
        try menuUnread()
        pinnedEditor()
        try await wechatEditor(desk)
        try independentEditors(desk)
        try await accountList()
    }

    static func accountMenu(_ desk: Desk) {
        let monitor = WorkspaceMonitor(desk) { [] }
        let commands = Commands(desk, panel: PanelHost(desk: desk, monitor: monitor))
        let menu = commands.settings().item(withTitle: "添加账号")?.submenu
        check(menu?.items.filter { !$0.isSeparatorItem }.map(\.title) ==
              ["添加微信账号", "添加 QQ 账号", "打开已有客户端", "管理应用分身"],
              "设置与侧栏共用添加账号菜单")
        let existing = menu?.item(withTitle: "打开已有客户端")?.submenu
        check(existing?.item(withTitle: "选择微信或 QQ…") != nil, "保留打开其他位置客户端入口")
        let copies = menu?.item(withTitle: "管理应用分身")?.submenu
        check(copies?.item(withTitle: "创建微信分身…") != nil, "可主动创建微信分身")
        check(copies?.items.contains(where: { $0.title.contains("WeChat2") }) == false,
              "不能通过管理菜单修改既有的外部分身")
    }

    static func fill(_ desk: Desk) async throws {
        let names = ["WeChat", "WeChat2", "QQ", "QQ", "WeChat3"]
        let items = names.enumerated().map { index, name -> Instance in
            let app = ClientApp(kind: name == "QQ" ? .qq : .wechat, url: URL(fileURLWithPath: "/Applications/\(name).app"))
            return Instance(app: app, pid: Int32(2130 + index), born: Double(index))
        }
        desk.syncInstances(items)
        desk.edit(desk.profiles[0].id, alias: "工作", avatar: nil)
        desk.edit(desk.profiles[1].id, alias: "家人和朋友", avatar: nil)
        let choice = WindowChoice(element: AXUIElementCreateApplication(getpid()),
                                  frame: CGRect(x: 0, y: 0, width: 850, height: 680),
                                  main: true, minimized: false, fullscreen: false, resizable: true)
        desk.scanned([items[0]: [choice], items[1]: [choice], items[2]: [choice], items[3]: [], items[4]: []],
                     sessions: Dictionary(uniqueKeysWithValues: items.map { ($0, .active) }))
        let layout = DockLayout(areas: [CGRect(x: 0, y: 0, width: 1440, height: 900)], compact: false)
        for owner in items.prefix(2) {
            let window = FixtureWindow(owner, WindowState(frame: choice.frame))
            _ = try await desk.group.select(window, in: layout)
        }
        desk.reflectGroup()
        desk.badges([DockLabel(url: items[0].app.url, label: "7")])
        check(desk.selected == items[1] && desk.nextUnread == items[0], "当前窗口与待处理窗口分别显示")
    }

    static func pinnedEditor() {
        let file = root.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let desk = Desk(storage: PreferencesFile(url: file), trusted: true)
        let client = ClientApp(kind: .qq, url: URL(fileURLWithPath: "/Applications/QQ.app"))
        desk.syncInstances([Instance(app: client, pid: 321, born: 1)])
        let previous = NSApp.windows
        let host = PanelHost(desk: desk, monitor: WorkspaceMonitor(desk) { [] })
        let commands = Commands(desk, panel: host)
        defer { host.hide() }
        let menu = commands.settings()
        guard let index = menu.items.firstIndex(where: { $0.title == "侧栏置顶" }),
              let rail = NSApp.windows.compactMap({ $0 as? RailPanel }).first(where: { !previous.contains($0) }),
              let row = desk.profiles.first else { return check(false, "定位侧栏和账号") }
        menu.performActionForItem(at: index)
        host.show()
        rail.center()
        let front = NSWorkspace.shared.frontmostApplication
        defer { if NSApp.isActive { _ = front?.activate(options: []) } }
        desk.action(.edit(row.id))
        settleWindows()
        guard let editor = NSApp.windows.first(where: { $0.isVisible && $0.contentView is NSHostingView<ProfileForm> })
        else { return check(false, "打开置顶侧栏的资料编辑器") }
        defer { editor.close() }
        func editorInFront() -> Bool {
            let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
            let ids = list.compactMap { $0[kCGWindowNumber as String] as? Int }
            guard let a = ids.firstIndex(of: editor.windowNumber),
                  let b = ids.firstIndex(of: rail.windowNumber) else { return false }
            return a < b && editor.level >= rail.level
        }
        check(rail.frame.intersects(editor.frame) && editorInFront(), "资料编辑器不会被居中的置顶侧栏挡住")
        menu.performActionForItem(at: index)
        check(editor.level == .normal && rail.level == .normal, "取消置顶也会降低已打开编辑器的层级")
        menu.performActionForItem(at: index)
        desk.action(.edit(row.id))
        settleWindows()
        check(editorInFront(), "再次打开同一编辑器也能显示在置顶侧栏前面")
    }

    static func editorLabels(_ root: AnyObject) -> [String] {
        let value: (() -> Any?)? = root.accessibilityValue
        var labels = [root.accessibilityTitle?(), root.accessibilityLabel?(), value?() as? String].compactMap { $0 }
        for child in root.accessibilityChildren?() ?? [] { labels += editorLabels(child as AnyObject) }
        return labels
    }

    private static func enterNickname(_ name: String, in view: NSView) -> Bool {
        if let field = view as? NSTextField, field.isEditable, field.isEnabled,
           field.window?.makeFirstResponder(field) == true, let editor = field.currentEditor() as? NSTextView {
            editor.selectAll(nil)
            editor.insertText(name, replacementRange: editor.selectedRange())
            field.window?.makeFirstResponder(nil)
            settleWindows()
            return field.stringValue == name
        }
        return view.subviews.contains { enterNickname(name, in: $0) }
    }

    static func wechatEditor(_ desk: Desk) async throws {
        let file = try makeCard(kind: .wechat)
        let card = try await Task.detached { try CardPhoto.read(file, kind: .wechat) }.value
        guard let row = desk.profiles.first(where: { $0.instance.app.kind == .wechat }) else { throw Failure.render }
        let editor = ProfileEditor()
        let front = NSWorkspace.shared.frontmostApplication
        defer { if NSApp.isActive { _ = front?.activate(options: []) } }
        editor.present(row, desk: desk)
        settleWindows()
        guard let view = NSApp.windows.compactMap({ $0.contentView as? NSHostingView<ProfileForm> })
            .first(where: { $0.rootView.draft.profile == row }) else { throw Failure.render }
        defer { view.window?.close() }
        let draft = view.rootView.draft
        let labels = editorLabels(view)
        check(view.window?.title.contains(row.title) == true, "编辑器标题显示要修改的账号，便于核对")
        let longName = String(repeating: "明", count: Roster.nameLimit + 1)
        draft.name = longName
        settleWindows()
        let warning = editorLabels(view).joined(separator: " ")
        check(warning.contains("最多") && warning.contains(String(Roster.nameLimit)), "昵称超限时给出可操作的提示")
        try snapshot(view, name: "profile-too-long")
        draft.name = row.alias
        settleWindows()
        check(labels.contains("导入资料截图…") && labels.contains("选择头像…") && labels.contains("昵称或备注"),
              "微信保留截图导入、手动选头像和昵称输入")
        let unavailable = ["识别微信资料", "识别 QQ 资料", "打开 QQ 并识别", "录屏", "自动识别"]
        let text = labels.joined(separator: "\n")
        check(!unavailable.contains(where: { text.contains($0) }),
              "微信编辑器不显示实时识别、自动匹配或录屏提示")
        check(!draft.automatic && draft.automaticChange == nil, "微信不继承 QQ 自动匹配开关")
        try snapshot(view, name: "wechat-profile-editor")
        draft.setAutomatic(true)
        draft.recognize()
        check(!draft.automatic && !draft.working && !draft.needsRecording && draft.warning == nil && draft.note == nil,
              "微信忽略自动匹配和实时识别请求，不进入录屏授权流程")
        draft.importCard(card)
        settleWindows()
        check(draft.name == "青山" && draft.avatar != nil && desk.profiles.contains(row), "导入微信截图只填充本地预览")
        check(enterNickname("手动备注", in: view) && draft.name == "手动备注", "微信昵称输入框可直接修改导入的昵称")
        draft.onSave()
        let saved = desk.profiles.first { $0.id == row.id }
        check(saved?.alias == "手动备注" && saved?.avatar == draft.avatar && desk.preferences.matchQQProfiles == true,
              "微信可修改截图中的昵称并保存头像，保留 QQ 自动匹配设置")
    }

    static func coveredSidebar(_ host: PanelHost, button: NSStatusBarButton) {
        host.show()
        defer { host.hide() }
        guard let rail = NSApp.windows.compactMap({ $0 as? RailPanel }).first(where: \.isVisible) else {
            return check(false, "显示侧栏后可获取窗口")
        }
        let margin: CGFloat = 12
        let cover = NSWindow(contentRect: rail.frame.insetBy(dx: -margin, dy: -margin),
                             styleMask: .borderless, backing: .buffered, defer: false)
        cover.ignoresMouseEvents = true
        cover.isReleasedWhenClosed = false
        cover.isOpaque = true
        cover.hasShadow = false
        defer { cover.close() }
        rail.animationBehavior = .none
        cover.animationBehavior = .none
        settleWindows()
        cover.orderFrontRegardless()
        settleWindows()
        check(rail.isVisible && !rail.occlusionState.contains(.visible), "普通侧栏能被另一扇窗口完全挡住")
        button.sendAction(button.action, to: button.target)
        settleWindows()
        check(rail.isVisible && rail.occlusionState.contains(.visible), "被遮挡时点一次菜单栏就能找回侧栏")
        button.sendAction(button.action, to: button.target)
        check(!rail.isVisible, "侧栏可见时再次点按仍能隐藏")
    }

    // 检查占用主线程期间，需要自行分发窗口遮挡状态变化的系统事件。
    private static func settleWindows() {
        let deadline = Date().addingTimeInterval(0.25)
        while Date() < deadline,
              let event = NSApp.nextEvent(matching: .any, until: deadline, inMode: .default, dequeue: true) {
            NSApp.sendEvent(event)
        }
    }

    static func take(_ desk: Desk, _ name: String, size: CGSize, inspect: (NSView) -> Void = { _ in }) throws {
        let dark = name.hasSuffix("night")
        let rect = CGRect(origin: .zero, size: size)
        let host = NSHostingView(rootView: RailView(desk: desk).environment(\.colorScheme, dark ? .dark : .light))
        let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.contentView = host
        host.sizingOptions = []
        host.frame = rect
        panel.setFrame(rect, display: true)
        panel.orderBack(nil)
        defer { panel.orderOut(nil) }
        RunLoop.current.run(until: Date().addingTimeInterval(0.18))
        host.layoutSubtreeIfNeeded()
        inspect(host)
        try snapshot(host, name: name)
    }

    static func snapshot(_ host: NSView, name: String) throws {
        let rect = host.bounds
        guard let rep = host.bitmapImageRepForCachingDisplay(in: rect) else { throw Failure.render }
        host.cacheDisplay(in: rect, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { throw Failure.render }
        try data.write(to: root.appendingPathComponent("\(name).png"))
        print(name, rep.pixelsWide, rep.pixelsHigh, data.count)
        guard hasContent(rep) else {
            print("界面为空，未检测到可见文字或图形")
            exit(1)
        }
    }

    static func hasContent(_ rep: NSBitmapImageRep) -> Bool {
        var tones = Set<Int>()
        for y in stride(from: 0, to: rep.pixelsHigh, by: 5) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 5) {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                      color.alphaComponent > 0.8 else { continue }
                tones.insert(Int(color.redComponent * 20))
            }
        }
        return tones.count > 8
    }
}
