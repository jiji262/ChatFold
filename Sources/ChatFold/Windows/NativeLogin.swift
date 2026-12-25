import AppKit
@preconcurrency import ApplicationServices

enum NativeLogin {
    enum Outcome: Equatable {
        case newInstance(Instance)
        case windowOnly, absent, disabled, ambiguous, permission, unavailable, unconfirmed
    }

    // 仅向目标进程的菜单发送一次 AXPress。快捷键在不同客户端的含义不同。
    static func request(_ owner: Instance) async -> Outcome {
        guard AXIsProcessTrusted() else { return .permission }
        guard !owner.hasExited else { return .unavailable }
        let app = AXUIElementCreateApplication(owner.pid)
        AXUIElementSetMessagingTimeout(app, AXUIElement.responseLimit)
        guard let items = ClientMenu.items(app, client: owner.app, where: owner.app.kind.isLoginItem)
        else { return .unavailable }
        guard let item = items.first else { return .absent }
        guard items.count == 1 else { return .ambiguous }
        let before = BeforeLogin(app: app)
        return await press(item, owner: owner, before: before)
    }

    private static func press(_ item: AXUIElement, owner: Instance, before: BeforeLogin) async -> Outcome {
        guard !Task.isCancelled, AXIsProcessTrusted() else { return .unavailable }
        // 客户端可能在枚举进程期间复用菜单项，按下前再次核对动作和状态。
        guard let enabled = item.flag(kAXEnabledAttribute) else { return .unavailable }
        guard enabled else { return .disabled }
        guard ClientMenu.press(item, owner: owner, where: owner.app.kind.isLoginItem) else { return .unavailable }
        // 超时也只观察，不重发。窗口还在创建时保持“添加账号”禁用，避免重复打开。
        return await before.waitForChange(owner)
    }
}

private struct BeforeLogin {
    private static let timeout = Duration.seconds(6)
    private static let interval = Duration.milliseconds(150)
    private let app: AXUIElement
    private let windows: [AXUIElement]?
    private let started = Date().timeIntervalSince1970

    init(app: AXUIElement) {
        self.app = app
        windows = app.read(kAXWindowsAttribute) as? [AXUIElement]
    }

    func waitForChange(_ owner: Instance) async -> NativeLogin.Outcome {
        let deadline = ContinuousClock.now + Self.timeout
        while !Task.isCancelled && ContinuousClock.now < deadline {
            let running = await ClientCatalog.running()
            guard !owner.hasExited, AXIsProcessTrusted() else { return .unconfirmed }
            if let added = AccountLaunch.started(after: started, like: owner, in: running) { return .newInstance(added) }
            if let windows, app.elements(kAXWindowsAttribute).contains(where: { !windows.contains($0) }) {
                return .windowOnly
            }
            try? await Task.sleep(for: Self.interval)
        }
        return .unconfirmed
    }
}
