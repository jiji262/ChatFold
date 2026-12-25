import AppKit
import ApplicationServices

// 只看窗口大小和菜单是否可用，不读取窗口标题、昵称或聊天内容。
enum ClientSession {
    // 客户端冷启动到出现登录窗口可能要十秒左右。
    private static let settling: TimeInterval = 20

    static func states(_ windows: [Instance: [WindowChoice]], last: [Instance: Session]) -> [Instance: Session] {
        windows.reduce(into: [:]) { result, item in
            result[item.key] = state(of: item.key, windows: item.value, last: last[item.key])
        }
    }

    static func state(of owner: Instance, windows: [WindowChoice], last: Session?) -> Session? {
        if windows.contains(where: { $0.canDock || $0.fullscreen }) { return .active }
        let app = AXUIElementCreateApplication(owner.pid)
        AXUIElementSetMessagingTimeout(app, AXUIElement.responseLimit)
        guard owner.liveApplication != nil, let all = app.read(kAXWindowsAttribute) as? [AXUIElement] else { return last }
        // 关掉主窗口留在后台很常见，见过主窗口后不必每轮都翻菜单。
        if all.isEmpty && last == .active { return last }
        let narrow = all.filter(isNarrow)
        let evidence = SessionEvidence(
            narrow: !narrow.isEmpty, fixed: narrow.contains { !$0.canWrite(kAXSizeAttribute) },
            menu: menu(app, client: owner.app), settled: isSettled(owner)
        )
        return evidence.judge(after: last)
    }

    static func isSettled(_ owner: Instance) -> Bool {
        Date().timeIntervalSince1970 - owner.born > settling
    }

    // 登录窗口明显窄于聊天主窗口。工具浮窗不算。
    private static func isNarrow(_ window: AXUIElement) -> Bool {
        AXUIElementSetMessagingTimeout(window, AXUIElement.responseLimit)
        let subrole = window.read(kAXSubroleAttribute) as? String
        guard subrole != kAXFloatingWindowSubrole, subrole != kAXSystemFloatingWindowSubrole,
              let frame = window.windowFrame else { return false }
        return frame.width < DockLayout.minimum.width
    }

    private static func menu(_ app: AXUIElement, client: ClientApp) -> SessionMenu? {
        guard let items = ClientMenu.items(app, client: client, where: client.kind.isSessionItem) else { return nil }
        guard !items.isEmpty else { return .absent }
        return items.contains { $0.flag(kAXEnabledAttribute) == true } ? .enabled : .disabled
    }
}
