import AppKit
import ApplicationServices

enum WindowReopener {
    enum Outcome { case existing, requested, missingControl, unavailable }

    // 只有非模态工具浮窗不影响主窗口重开，模态框和未知窗口均不盲按。
    static func request(_ owner: Instance, allowed: @MainActor @Sendable () -> Bool) async -> Outcome {
        guard AXIsProcessTrusted(), owner.liveApplication != nil else { return .unavailable }
        let app = AXUIElementCreateApplication(owner.pid)
        AXUIElementSetMessagingTimeout(app, AXUIElement.responseLimit)
        guard let windows = app.read(kAXWindowsAttribute) as? [AXUIElement] else { return .unavailable }
        guard windows.allSatisfy(isUtilityPanel) else { return .existing }
        guard let item = ClientStatus.item(app, owner: owner) else { return .missingControl }
        guard owner.liveApplication != nil, AXIsProcessTrusted(), await allowed() else { return .unavailable }
        let result = AXUIElementPerformAction(item, kAXPressAction as CFString)
        // 客户端可能忙于创建窗口而没能及时应答。此时重发反而会再次关闭窗口。
        return result == .success || result == .cannotComplete ? .requested : .missingControl
    }

    private static func isUtilityPanel(_ window: AXUIElement) -> Bool {
        AXUIElementSetMessagingTimeout(window, AXUIElement.responseLimit)
        return window.read(kAXSubroleAttribute) as? String == kAXFloatingWindowSubrole
            && window.flag(kAXModalAttribute) == false
    }

    @MainActor
    static func openUnique(_ owner: Instance) async -> Bool {
        // 系统按路径重开应用，多开同一路径时不能据此确定账号。
        guard owner.liveApplication != nil,
              ClientCatalog.running().filter({ $0.app == owner.app }) == [owner] else { return false }
        let options = NSWorkspace.OpenConfiguration()
        options.createsNewApplicationInstance = false
        options.allowsRunningApplicationSubstitution = false
        options.addsToRecentItems = false
        options.promptsUserIfNeeded = false
        let app = try? await NSWorkspace.shared.openApplication(at: owner.app.url, configuration: options)
        return app?.processIdentifier == owner.pid && owner.liveApplication != nil
    }
}
