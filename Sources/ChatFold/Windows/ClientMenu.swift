import AppKit
import ApplicationServices

// 只读取客户端自己的应用、文件和账号菜单，窗口菜单可能带有联系人名称，不去遍历。
enum ClientMenu {
    // 返回 nil 表示没能完整读出菜单，不能据此认为缺少某一项。
    static func items(_ app: AXUIElement, client: ClientApp, where match: (String) -> Bool) -> [AXUIElement]? {
        guard let bar = app.element(kAXMenuBarAttribute) else { return nil }
        let allowed = [client.displayName, client.kind.name, "文件", "File", "账号", "帐号", "帳號", "Account",
                       client.kind == .wechat ? "WeChat" : "QQ"]
        var menus: [AXUIElement] = []
        for menu in bar.elements(kAXChildrenAttribute) {
            guard let name = title(menu) else { return nil }
            if allowed.contains(name) { menus.append(menu) }
        }
        guard !menus.isEmpty else { return nil }
        var found: [AXUIElement] = []
        for menu in menus {
            guard let root = menu.elements(kAXChildrenAttribute).first,
                  let items = root.read(kAXChildrenAttribute) as? [AXUIElement] else { return nil }
            for item in items {
                guard let matched = matches(item, match) else { return nil }
                if matched { found.append(item) }
            }
        }
        return found
    }

    // 只向目标进程按一次。结果未知时也不重发，由调用方观察窗口和进程变化。
    static func press(_ item: AXUIElement, owner: Instance, where match: (String) -> Bool) -> Bool {
        var pid: pid_t = 0
        guard !owner.hasExited, AXUIElementGetPid(item, &pid) == .success, pid == owner.pid,
              matches(item, match) == true else { return false }
        let result = AXUIElementPerformAction(item, kAXPressAction as CFString)
        return result == .success || result == .cannotComplete
    }

    private static func matches(_ item: AXUIElement, _ match: (String) -> Bool) -> Bool? {
        guard let role = item.read(kAXRoleAttribute) as? String else { return nil }
        guard role == kAXMenuItemRole else { return false }
        return title(item).map(match)
    }

    private static func title(_ item: AXUIElement) -> String? {
        var text: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &text)
        // 分隔线可以没有标题。通信失败时不能推断客户端缺少多开入口。
        if result == .noValue || result == .attributeUnsupported { return "" }
        return result == .success ? text as? String : nil
    }
}
