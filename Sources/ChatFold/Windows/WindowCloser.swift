import AppKit
@preconcurrency import ApplicationServices

// 只操作已贴合的窗口引用。不能按应用名发 ⌘W，也不能将关闭命令发给当前前台。
struct WindowCloser: Sendable {
    struct Dismissed: Sendable {
        let owner: Instance
        let otherWindows: [AXUIElement]
    }

    let owner: Instance
    let element: AXUIElement
    private static let timeout = Duration.milliseconds(900)
    private static let interval = Duration.milliseconds(35)

    @MainActor
    init(_ window: ManagedWindow) {
        owner = window.owner
        element = window.element
    }

    static func close(_ targets: [Self]) async -> [Dismissed] {
        await withTaskGroup(of: Dismissed?.self) { tasks in
            for target in targets {
                tasks.addTask { await target.perform() }
            }
            var closed: [Dismissed] = []
            for await result in tasks {
                if let result { closed.append(result) }
            }
            return closed
        }
    }

    private func perform() async -> Dismissed? {
        guard AXIsProcessTrusted(), owner.liveApplication != nil, belongsToOwner(element) else { return nil }
        let app = AXUIElementCreateApplication(owner.pid)
        AXUIElementSetMessagingTimeout(app, AXUIElement.responseLimit)
        guard let windows = app.read(kAXWindowsAttribute) as? [AXUIElement],
              windows.contains(where: { CFEqual($0, element) }), let button = closeButton,
              AXIsProcessTrusted(), owner.liveApplication != nil else { return nil }
        let result = AXUIElementPerformAction(button, kAXPressAction as CFString)
        // 已发出请求后只读回，不重按，以免关闭用户刚打开的新窗口。
        guard result == .success || result == .cannotComplete else { return nil }
        let deadline = ContinuousClock.now + Self.timeout
        repeat {
            if element.isGone || containsTarget(app) == false {
                return Dismissed(owner: owner, otherWindows: windows.filter { !CFEqual($0, element) })
            }
            try? await Task.sleep(for: Self.interval)
        } while ContinuousClock.now < deadline && !Task.isCancelled
        return nil
    }

    private func containsTarget(_ app: AXUIElement) -> Bool? {
        let windows = app.read(kAXWindowsAttribute) as? [AXUIElement]
        return windows?.contains { CFEqual($0, element) }
    }

    private func belongsToOwner(_ item: AXUIElement) -> Bool {
        var pid: pid_t = 0
        return AXUIElementGetPid(item, &pid) == .success && pid == owner.pid
    }

    private var closeButton: AXUIElement? {
        guard element.read(kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
              element.flag(kAXModalAttribute) == false, element.fullScreenState == false,
              let raw = element.read(kAXCloseButtonAttribute),
              CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        let button = raw as! AXUIElement
        AXUIElementSetMessagingTimeout(button, AXUIElement.responseLimit)
        guard belongsToOwner(button), button.read(kAXRoleAttribute) as? String == kAXButtonRole,
              button.flag(kAXEnabledAttribute) == true else { return nil }
        return button
    }
}
