import AppKit
import SwiftUI

extension RenderChecks {
    static func deferredMatches() throws {
        let file = root.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let desk = Desk(storage: PreferencesFile(url: file), trusted: true)
        let app = ClientApp(kind: .qq, url: URL(fileURLWithPath: "/Applications/QQ.app"))
        let a = Instance(app: app, pid: 700, born: 10)
        let b = Instance(app: app, pid: 701, born: 20)
        let c = Instance(app: app, pid: 702, born: 30)
        let real = AccountDetails(name: "同名", avatar: Data([1]), signature: Data([1]))
        let fileCard = AccountDetails(name: "工作", avatar: Data([2]), signature: Data([2]))
        desk.syncInstances([a])
        desk.observeAccounts([a: AccountDetails(name: "同名")])
        desk.save(desk.profiles[0], details: desk.display(desk.profiles[0]).details, automatic: true)
        check(!desk.profiles[0].customized, "只开启自动识别不把临时昵称锁成个人备注")
        desk.save(desk.profiles[0], details: fileCard)
        desk.observeAccounts([a: real])
        check(desk.profiles[0].signature == real.signature && desk.profiles[0].avatar == fileCard.avatar,
              "导入头像用于显示，自动匹配沿用本人顶栏的标记")
        desk.syncInstances([b, c])
        desk.observeAccounts([b: real])
        check(desk.profiles.allSatisfy { !$0.customized }, "同路径另一个账号未知时继续等待")
        desk.syncInstances([b])
        check(desk.profiles.first?.alias == "工作", "另一个进程退出后立即重试等待中的匹配")
        desk.syncInstances([a, c])
        desk.observeAccounts([a: real, c: real])
        let current = desk.profiles[0]
        var renamed = desk.display(current).details
        renamed.name = "另一个"
        desk.save(current, details: renamed)
        check(desk.saved(for: desk.profiles[1]).contains(where: { $0.alias == "工作" }),
              "两份预览相同时，手动保存其一不能删除离线资料")
        let target = desk.profiles[1]
        desk.save(target, details: AccountDetails(name: "手动备注"))
        let withAlias = desk.display(desk.profiles[1])
        check(withAlias.alias == "手动备注" && withAlias.avatar == real.avatar,
              "启用自动识别后，手动备注与自动预览头像可以同时显示")
        desk.save(desk.profiles[1], details: AccountDetails(name: "手动备注"), automatic: false)
        check(desk.display(desk.profiles[1]).avatar == nil, "关闭自动识别时移除没有确认保存的头像")
    }

    static func accountSuggestions(_ desk: Desk) {
        let row = desk.profiles.first { $0.instance.app.kind == .qq }!
        let first = AccountDetails(name: "山谷")
        let windows = desk.choices
        desk.observeAccounts([row.instance: first])
        check(desk.display(row).title == "山谷", "首次发现时预览 QQ 本人昵称")
        let remembered = desk.profiles.first { $0.id == row.id }
        check(remembered?.nickname == "山谷" && remembered?.customized == false, "记住本人昵称供离线列出，不写成个人备注")
        desk.setTrust(false)
        check(desk.display(row).title == row.title, "撤销辅助功能授权后移除未经确认的资料")
        desk.setTrust(true)
        desk.scanned(windows)
        let previous = Instance(app: row.instance.app, pid: row.instance.pid, born: row.instance.born - 1)
        desk.observeAccounts([previous: first])
        check(desk.display(row).title == row.title, "忽略旧进程迟到的资料")
        desk.observeAccounts([row.instance: first])
        let custom = AccountDetails(name: "工作 QQ")
        desk.save(row, details: custom)
        let saved = desk.profiles.first { $0.instance == row.instance }!
        check(desk.display(saved).title == custom.name, "本人昵称不覆盖用户备注")
    }

    static func makeCard(portrait: Bool = true, kind: ClientKind = .qq) throws -> URL {
        let size = CGSize(width: 840, height: 640)
        let account = kind == .wechat ? "微信号：sample_user" : "QQ号：12345678"
        let picture = NSImage(size: size, flipped: true) { bounds in
            NSColor.white.setFill()
            bounds.fill()
            if portrait {
                NSColor.systemBlue.setFill()
                NSBezierPath(ovalIn: CGRect(x: 52, y: 59, width: 140, height: 140)).fill()
            }
            let title: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: 46),
                                                       .foregroundColor: NSColor.black]
            let line: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 34),
                                                      .foregroundColor: NSColor.darkGray]
            ("青山" as NSString).draw(at: CGPoint(x: 224, y: 70), withAttributes: title)
            (account as NSString).draw(at: CGPoint(x: 224, y: 145), withAttributes: line)
            return true
        }
        guard let source = picture.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw Failure.render
        }
        let cardName = kind == .wechat ? "wechat-card.png" : "card-fixture.png"
        let image = root.appendingPathComponent(portrait ? cardName : "no-portrait.png")
        try NSBitmapImageRep(cgImage: source).representation(using: .png, properties: [:])?.write(to: image)
        return image
    }

    static func recognizeCard(_ desk: Desk) async throws {
        let image = try makeCard()
        let card = try await Task.detached { try CardPhoto.read(image, kind: .qq) }.value
        guard let result = card.suggestion, let data = result.avatar, let avatar = NSBitmapImageRep(data: data) else {
            return check(false, "从实际 PNG 提取昵称和头像")
        }
        check(result.name == "青山", "Vision 还原资料截图中的中文昵称")
        let center = avatar.colorAt(x: avatar.pixelsWide / 2, y: avatar.pixelsHigh / 2)?.usingColorSpace(.deviceRGB)
        check(avatar.pixelsWide == avatar.pixelsHigh && avatar.pixelsWide <= 192 &&
              (center?.redComponent ?? 1) < 0.3, "实际头像裁剪只保留左侧蓝色圆形区域")
        let edge = avatar.colorAt(x: avatar.pixelsWide * 97 / 100, y: avatar.pixelsHigh / 2)?.usingColorSpace(.deviceRGB)
        check((edge?.redComponent ?? 1) < 0.3, "按头像边缘校正裁剪，不在右侧留下白边")
        let blank = try makeCard(portrait: false)
        let plain = try await Task.detached { try CardPhoto.read(blank, kind: .qq) }.value
        check(plain.suggestion?.name == "青山" && plain.suggestion?.avatar == nil && plain.suggestion?.signature == nil,
              "没有头像的资料卡不生成空白图片或错误的匹配标记")
        check(result.signature != nil && card.suggestion?.signature == result.signature, "同一份资料得到相同匹配标记")
        let other = try await Task.detached { try CardPhoto.read(image, kind: .wechat) }.value
        check(other.suggestion == nil, "微信编辑器拒绝识别 QQ 卡片")
        guard let row = desk.profiles.first(where: { $0.instance.app.kind == .qq }) else { throw Failure.render }
        let draft = ProfileDraft(row)
        draft.importCard(card)
        check(draft.name == "青山" && draft.avatar == data, "资料卡导入先填充预览")
        check(desk.profiles.contains(row), "确认前不改动侧栏资料")
        draft.importCard(other)
        check(draft.warning != nil && draft.name == "青山" && draft.avatar == data, "无效截图不覆盖已识别内容")
        draft.importCard(card)
        draft.name = "青山"
        desk.save(row, details: draft.details, automatic: true)
        let saved = try JSONEncoder().encode(desk.preferences)
        check(!String(decoding: saved, as: UTF8.self).contains("12345678"), "不保存账号原文")
        check(desk.preferences.matchQQProfiles == true, "仅在保存时写入 QQ 自动识别选择")
        let square = CGRect(x: 10, y: 20, width: 50, height: 50)
        draft.useCrop(square)
        check(draft.avatar != nil && draft.avatar != data && draft.details.signature == result.signature,
              "调整头像仍用识别时的资料匹配")
        draft.useCrop(CGRect(x: -60, y: -80, width: 12, height: 12))
        check(draft.warning != nil && draft.avatar != nil, "拒绝越界截图，不清空头像")
        draft.importCard(CardPhoto(image: card.image, kind: .qq, layout: nil))
        draft.useCrop(square)
        check(draft.details.signature == nil, "手动框选未能识别的新图时，不可保留上一张图的匹配标记")
        desk.save(row, details: AccountDetails(name: "过时的窗口"))
        check(desk.profiles.first(where: { $0.id == row.id })?.alias == "青山", "迟到的保存不能覆盖同期恢复的资料")
    }

    static func dragReturns() {
        let panel = RailPanel(contentRect: CGRect(x: 120, y: 200, width: 236, height: 490),
                              styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        let grip = DragGrip.GripView()
        panel.contentView = grip
        var ends: [Bool] = []
        panel.userMoved = { _, end in ends.append(end) }
        func event(_ kind: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: kind, location: .zero, modifierFlags: [], timestamp: 1,
                               windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1,
                               pressure: 1)!
        }
        grip.mouseDown(with: event(.leftMouseDown))
        grip.mouseUp(with: event(.leftMouseUp))
        check(ends.isEmpty, "单击拖动区不挪动客户端")
        grip.mouseDown(with: event(.leftMouseDown))
        grip.mouseDragged(with: event(.leftMouseDragged))
        grip.mouseUp(with: event(.leftMouseUp))
        check(ends == [false, true], "拖回原点仍结束拖动")
        panel.close()
    }

    static func pinning() throws {
        let file = root.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let store = PreferencesFile(url: file)
        var legacy = Preferences()
        legacy.compact = true
        try store.write(legacy)
        let desk = Desk(storage: store, trusted: true)
        let monitor = WorkspaceMonitor(desk) { [] }
        let previous = NSApp.windows
        let host = PanelHost(desk: desk, monitor: monitor)
        defer { host.hide(); monitor.stop() }
        guard let rail = NSApp.windows.compactMap({ $0 as? RailPanel }).first(where: { !previous.contains($0) }) else {
            return check(false, "获取侧栏窗口")
        }
        let commands = Commands(desk, panel: host)
        let normal = { rail.level == .normal && !rail.isFloatingPanel &&
            !rail.collectionBehavior.contains(.canJoinAllSpaces) && !rail.collectionBehavior.contains(.fullScreenAuxiliary) }
        check(normal() && desk.compact, "保留旧配置，默认使用普通窗口且不覆盖所有桌面")
        let title = "侧栏置顶"
        let menu = commands.settings()
        guard let index = menu.items.firstIndex(where: { $0.title == title }) else {
            return check(false, "设置中提供侧栏置顶开关")
        }
        check(menu.items[index].state == .off, "旧版无置顶偏好时菜单默认关闭")
        menu.performActionForItem(at: index)
        check(rail.level == .floating && rail.isFloatingPanel && rail.collectionBehavior.contains(.canJoinAllSpaces),
              "点选置顶立即恢复浮动侧栏")
        let reloaded = Desk(storage: PreferencesFile(url: file), trusted: true)
        let newHost = PanelHost(desk: reloaded, monitor: WorkspaceMonitor(reloaded) { [] })
        let reopened = Commands(reloaded, panel: newHost)
        check(reopened.settings().item(withTitle: title)?.state == .on && reloaded.compact, "重新读取时保留置顶和原设置")
        menu.performActionForItem(at: index)
        check(normal() && commands.settings().item(withTitle: title)?.state == .off && !rail.isVisible,
              "取消置顶当即恢复普通层级且不会唤起隐藏的侧栏")
    }

    static func menuUnread() throws {
        let file = root.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let desk = Desk(storage: PreferencesFile(url: file), trusted: true)
        desk.change { $0.hotkeys = false }
        let client = ClientApp(kind: .qq, url: URL(fileURLWithPath: "/Applications/QQ.app"))
        let owner = Instance(app: client, pid: 123, born: 1)
        desk.syncInstances([owner])
        let monitor = WorkspaceMonitor(desk) { [owner] }
        let host = PanelHost(desk: desk, monitor: monitor)
        let commands = Commands(desk, panel: host)
        commands.start()
        defer { commands.stop(); monitor.stop() }
        func button(in view: NSView) -> NSStatusBarButton? {
            if let item = view as? NSStatusBarButton, item.target === commands { return item }
            return view.subviews.compactMap { button(in: $0) }.first
        }
        let views = NSApp.windows.compactMap(\.contentView)
        guard let item = views.compactMap({ button(in: $0) }).first else {
            return check(false, "定位叠语的真实菜单栏按钮")
        }
        check(!hasRedDot(item), "没有未读时菜单栏保持原图标")
        desk.badges([], status: [owner: "7"])
        let pixels = try menuPixels(item)
        try pixels.representation(using: .png, properties: [:])?.write(to: root.appendingPathComponent("status-unread.png"))
        check(hasRedDot(item) && item.toolTip?.contains("未读 7") == true, "菜单栏显示红点并提示未读数")
        coveredSidebar(host, button: item)
        desk.badges([], status: [owner: "0"])
        check(!hasRedDot(item), "最后一个账号清零后菜单栏移除红点")
        desk.badges([], status: [owner: "5"])
        desk.toggleBadges()
        check(!hasRedDot(item), "关闭显示未读数立即隐藏红点")
    }

    static func menuPixels(_ button: NSStatusBarButton) throws -> NSBitmapImageRep {
        button.layoutSubtreeIfNeeded()
        guard let rep = button.bitmapImageRepForCachingDisplay(in: button.bounds) else { throw Failure.render }
        button.cacheDisplay(in: button.bounds, to: rep)
        return rep
    }

    static func hasRedDot(_ button: NSStatusBarButton) -> Bool {
        guard let rep = try? menuPixels(button) else { return false }
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                let red = c.redComponent > 0.8 && c.greenComponent < 0.5 && c.blueComponent < 0.5
                if red && c.alphaComponent > 0.7 { return true }
            }
        }
        return false
    }

    static func independentEditors(_ desk: Desk) throws {
        let editor = ProfileEditor()
        let initial = Set(NSApp.windows.map(ObjectIdentifier.init))
        let pair = desk.profiles.filter { $0.instance.app.kind == .qq }
        let front = NSWorkspace.shared.frontmostApplication
        for row in pair { editor.present(row, desk: desk) }
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        let windows = NSApp.windows.filter { !initial.contains(ObjectIdentifier($0)) && $0.isVisible && $0 is NSPanel }
        check(windows.count == 2, "两份 QQ 的编辑面板相互独立")
        check(windows.allSatisfy { $0.level == .normal }, "编辑面板不会持续遮挡其他应用")
        check(Set(windows.map(\.title)).count == 2, "编辑面板可区分目标窗口")
        for (index, window) in windows.enumerated() {
            guard let view = window.contentView as? NSHostingView<ProfileForm> else {
                check(false, "定位实际编辑视图")
                continue
            }
            let draft = view.rootView.draft
            let labels = editorLabels(view)
            let action = draft.profile.instance == pair.first?.instance ? "识别 QQ 资料" : "打开 QQ 并识别"
            check(labels.contains(action) && labels.contains("打开 QQ 时自动识别头像并匹配已存资料"),
                  "QQ 保留「\(action)」和自动匹配")
            if draft.avatar != nil { try snapshot(view, name: "profile-editor") }
            if index == 0 { draft.automatic = false }
            check(view.fittingSize.height <= view.bounds.height + 1, "编辑器完整显示预览与操作按钮")
            draft.name = "标识 \(draft.profile.instance.pid)"
            draft.onSave()
        }
        check(desk.preferences.matchQQProfiles == false, "旧编辑器只改备注时不重新开启自动识别")
        let labels = desk.profiles.filter { $0.instance.app.kind == .qq }.map(\.title)
        check(labels == ["标识 2132", "标识 2133"], "保存不同编辑器时写回各自的实例")
        if NSApp.isActive { _ = front?.activate(options: []) }
    }

    static func check(_ condition: Bool, _ description: String) {
        print(condition ? "通过 · \(description)" : "失败 · \(description)")
        if !condition { failures += 1 }
    }
}
