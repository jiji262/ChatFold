import AppKit
@preconcurrency import ApplicationServices

struct QQHeader: Equatable, Sendable {
    let name: String
    let region: QQAvatarRegion
    // 当前 QQ 顶栏的头像中心。命中点只用于查找控件，绝不向该坐标发送点击。
    private static let avatarCenter = CGPoint(x: 80, y: 20)

    static func find(_ owner: Instance) -> Self? {
        guard owner.app.kind == .qq, AXIsProcessTrusted(), owner.liveApplication != nil else { return nil }
        let app = AXUIElementCreateApplication(owner.pid)
        AXUIElementSetMessagingTimeout(app, AXUIElement.responseLimit)
        let choices = WindowScan.choices(for: owner).filter { !$0.minimized && $0.canDock }
        for choice in choices {
            if let header = locate(app, in: choice, owner: owner) { return header }
        }
        return nil
    }

    private static func locate(_ app: AXUIElement, in window: WindowChoice, owner: Instance) -> Self? {
        let x = Float(window.frame.minX + avatarCenter.x)
        let y = Float(window.frame.minY + avatarCenter.y)
        var target: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, x, y, &target) == .success,
              let avatar = target, avatar.hasClass("user-avatar"),
              avatar.read(kAXRoleAttribute) as? String == kAXButtonRole,
              let parent = avatar.element(kAXWindowAttribute), CFEqual(parent, window.element),
              let container = avatar.element(kAXParentAttribute), container.hasClass("user-profile-card__avatar"),
              let card = container.element(kAXParentAttribute), card.hasClass("topbar-profile"),
              let name = nickname(card), let bounds = avatar.windowFrame else { return nil }
        let rect = bounds.offsetBy(dx: -window.frame.minX, dy: -window.frame.minY)
        guard rect.contains(avatarCenter), rect.width == rect.height, (16...40).contains(rect.width),
              rect.minY >= 0, rect.maxY <= 40 else { return nil }
        return Self(name: name, region: QQAvatarRegion(owner: owner, frame: window.frame, area: rect))
    }

    private static func nickname(_ card: AXUIElement) -> String? {
        // 限定在本人资料控件的昵称子项，不遍历消息、联系人或会话列表。
        guard let field = card.elements(kAXChildrenAttribute).first(where: { $0.hasClass("profile-nickname__text") }),
              let value = field.elements(kAXChildrenAttribute).first,
              value.read(kAXRoleAttribute) as? String == kAXStaticTextRole,
              let text = value.read(kAXValueAttribute) as? String else { return nil }
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= Roster.nameLimit, !name.contains("\n") else { return nil }
        return name
    }
}

extension AXUIElement {
    func element(_ name: String) -> AXUIElement? {
        guard let value = read(name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let item = value as! AXUIElement
        AXUIElementSetMessagingTimeout(item, Self.responseLimit)
        return item
    }

    func elements(_ name: String) -> [AXUIElement] {
        read(name) as? [AXUIElement] ?? []
    }

    fileprivate func hasClass(_ name: String) -> Bool {
        (read("AXDOMClassList") as? [String])?.contains(name) == true
    }
}
