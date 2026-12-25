import AppKit
import ApplicationServices

enum NativeLogout {
    enum Outcome: Equatable {
        // 账号已退出。留下的进程只剩登录窗口，可能是原进程，也可能是客户端自行重启后的新进程。
        case signedOut(leftover: Instance?)
        case absent        // 完整读过菜单，客户端确实没有退出账号
        case unavailable   // 菜单读不到、不可用或有歧义，没有发出请求
        case unconfirmed   // 已发出请求，但账号仍在线
    }

    private static let timeout = Duration.seconds(8)
    private static let restartLimit = Duration.seconds(3)
    private static let interval = Duration.milliseconds(150)
    private static let readAttempts = 4

    // 只按一次客户端自己的退出账号菜单。
    static func request(_ owner: Instance) async -> Outcome {
        guard AXIsProcessTrusted(), !owner.hasExited else { return .unavailable }
        let match = owner.app.kind.isLogoutItem
        guard let items = await menuItems(owner, where: match) else { return .unavailable }
        guard let item = items.first else { return .absent }
        guard items.count == 1, item.flag(kAXEnabledAttribute) == true else { return .unavailable }
        let pressed = Date().timeIntervalSince1970
        guard !Task.isCancelled, ClientMenu.press(item, owner: owner, where: match) else { return .unavailable }
        return await waitForEnd(owner, since: pressed)
    }

    // 客户端忙时单次读取可能超时。读取没有副作用，可以多试几次。
    private static func menuItems(_ owner: Instance, where match: (String) -> Bool) async -> [AXUIElement]? {
        let app = AXUIElementCreateApplication(owner.pid)
        AXUIElementSetMessagingTimeout(app, AXUIElement.responseLimit)
        for _ in 0..<readAttempts {
            if let items = ClientMenu.items(app, client: owner.app, where: match) { return items }
            try? await Task.sleep(for: interval)
        }
        return nil
    }

    private static func waitForEnd(_ owner: Instance, since pressed: TimeInterval) async -> Outcome {
        let deadline = ContinuousClock.now + timeout
        while !Task.isCancelled && ContinuousClock.now < deadline {
            if owner.hasExited {
                return .signedOut(leftover: await successor(of: owner, since: pressed))
            }
            let windows = WindowScan.choices(for: owner)
            if ClientSession.state(of: owner, windows: windows, last: nil) == .login {
                return .signedOut(leftover: owner)
            }
            try? await Task.sleep(for: interval)
        }
        return .unconfirmed
    }

    private static func successor(of owner: Instance, since pressed: TimeInterval) async -> Instance? {
        let deadline = ContinuousClock.now + restartLimit
        while !Task.isCancelled && ContinuousClock.now < deadline {
            let running = await ClientCatalog.running()
            if let next = AccountLaunch.started(after: pressed, like: owner, in: running) { return next }
            try? await Task.sleep(for: interval)
        }
        return nil
    }
}

// 只发正常退出请求。客户端弹出提示时等本人处理，绝不强制结束，以免丢失数据。
enum ClientQuit {
    private static let timeout = Duration.seconds(10)
    private static let interval = Duration.milliseconds(150)

    static func request(_ owner: Instance) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        var asked = false
        while !Task.isCancelled && !owner.hasExited && ContinuousClock.now < deadline {
            // 刚启动的进程还收不到请求，等它就绪。发出后不再重复。
            if !asked, let app = owner.liveApplication, app.isFinishedLaunching { asked = app.terminate() }
            try? await Task.sleep(for: interval)
        }
        return owner.hasExited
    }
}
