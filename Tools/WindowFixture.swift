import AppKit

@MainActor
private final class ReopenFixture: NSObject {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let window: NSWindow

    init(_ window: NSWindow, title: String) {
        self.window = window
        super.init()
        item.button?.title = title
        item.button?.target = self
        item.button?.action = #selector(showWindow)
    }

    @objc private func showWindow() {
        item.button?.title = ""
        window.orderBack(nil)
    }
}

@MainActor
private final class SettingsFixture: NSObject {
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let window: NSWindow

    init(_ window: NSWindow) {
        self.window = window
        super.init()
        status.button?.title = "1"
        let menu = NSMenu()
        let entry = menu.addItem(withTitle: "微信", action: nil, keyEquivalent: "")
        let items = NSMenu(title: "微信")
        items.addItem(withTitle: "设置", action: #selector(openSettings), keyEquivalent: ",").target = self
        entry.submenu = items
        NSApp.mainMenu = menu
        window.title = "设置"
        window.setFrame(CGRect(x: 120, y: 140, width: 640, height: 560), display: false)
    }

    @objc private func openSettings() {
        status.button?.title = "2"
        window.orderBack(nil)
    }
}

// 客户端刷新菜单时可能保留同一个菜单对象，却已将动作改成切换账号。
@MainActor
private final class ChangingLoginItem: NSMenuItem {
    private var firstRead = true

    override func accessibilityTitle() -> String? {
        defer { firstRead = false }
        return firstRead ? "多账号登录" : "切换账号"
    }
}

@MainActor
private final class LoginFixture: NSObject {
    let window: NSWindow
    let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    init(_ window: NSWindow, mode: String) {
        self.window = window
        super.init()
        status.button?.title = "1"
        let bar = NSMenu()
        let items = NSMenu(title: "QQ")
        items.autoenablesItems = false
        bar.addItem(withTitle: "QQ", action: nil, keyEquivalent: "").submenu = items
        for title in ["退出账号", "切换账号", "发起会话"] {
            items.addItem(withTitle: title, action: #selector(wrong), keyEquivalent: "").target = self
        }
        let titles = ["login": ["多账号登录"], "login-disabled": ["多账号登录"],
                      "login-duplicate": ["添加账号", "多账号登录"], "login-none": []]
        for name in titles[mode] ?? [] {
            let entry = items.addItem(withTitle: name, action: #selector(add), keyEquivalent: "")
            entry.target = self
            entry.isEnabled = mode != "login-disabled"
        }
        if mode == "login-changed" {
            let changed = ChangingLoginItem(title: "多账号登录", action: #selector(wrong), keyEquivalent: "")
            changed.target = self
            items.addItem(changed)
        }
        NSApp.mainMenu = bar
    }

    @objc private func wrong() { status.button?.title = "9" }

    @objc private func add() {
        status.button?.title = "2"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [window] in window.orderBack(nil) }
    }
}

// 模拟退出账号：主窗口换成窄小的登录窗口，或停在确认状态、拒绝退出进程。
@MainActor
private final class LogoutFixture: NSObject, NSApplicationDelegate {
    private let main: NSWindow
    private let mode: String
    private let login = NSWindow(contentRect: NSRect(x: 420, y: 260, width: 320, height: 420),
                                 styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var leaveItem: NSMenuItem?

    init(_ window: NSWindow, mode: String) {
        main = window
        self.mode = mode
        super.init()
        status.button?.title = "1"
        login.isReleasedWhenClosed = false
        login.alphaValue = 0
        login.ignoresMouseEvents = true
        let bar = NSMenu()
        let items = NSMenu(title: "QQ")
        items.autoenablesItems = false
        bar.addItem(withTitle: "QQ", action: nil, keyEquivalent: "").submenu = items
        for title in ["切换账号", "多账号登录", "退出QQ"] {
            items.addItem(withTitle: title, action: #selector(wrong), keyEquivalent: "").target = self
        }
        if mode != "logout-none" {
            leaveItem = items.addItem(withTitle: "退出账号", action: #selector(leave), keyEquivalent: "")
            leaveItem?.target = self
            leaveItem?.isEnabled = mode != "logout-disabled"
        }
        if mode == "logout-double" {
            items.addItem(withTitle: "退出登录", action: #selector(wrong), keyEquivalent: "").target = self
        }
        NSApp.mainMenu = bar
        NSApp.delegate = self
        (mode == "logout-login" ? login : main).orderBack(nil)
    }

    @objc private func wrong() { status.button?.title = "9" }

    @objc private func leave() {
        status.button?.title = "2"
        guard mode != "logout-confirm" else { return }
        main.close()
        leaveItem?.isEnabled = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [login] in login.orderBack(nil) }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        mode == "logout-stuck" ? .terminateCancel : .terminateNow
    }
}

// 只作为跨进程回归用的目标窗口，透明、不可点。
@main
@MainActor
enum WindowFixture {
    static func main() {
        let app = NSApplication.shared
        let name = CommandLine.arguments.last ?? "A"
        let loginMode = name.hasPrefix("login")
        let logoutMode = name.hasPrefix("logout")
        app.setActivationPolicy(["badge", "settings"].contains(name) || loginMode || logoutMode ? .regular : .accessory)
        if name == "badge" {
            DispatchQueue.main.async {
                app.dockTile.badgeLabel = "7"
                app.dockTile.display()
            }
        }
        let rect = name == "A" || name == "reopen-floating"
            ? NSRect(x: 60, y: 130, width: 680, height: 460)
            : NSRect(x: 310, y: 170, width: 580, height: 420)
        let style: NSWindow.StyleMask = [.titled, .resizable, .miniaturizable, .closable]
        let win = NSWindow(contentRect: rect, styleMask: style, backing: .buffered, defer: false)
        win.isRestorable = false
        win.isReleasedWhenClosed = false
        win.title = ["auto": "QQ", "reopen-auto": "微信", "A": "QQ", "B": "QQ"][name] ?? "ChatFold \(name)"
        win.alphaValue = 0
        win.ignoresMouseEvents = true
        let title = name.hasPrefix("reopen-count-") ? String(name.dropFirst("reopen-count-".count)) : "测"
        let opener = name.hasPrefix("reopen") ? ReopenFixture(win, title: title) : nil
        let settings = name == "settings" ? SettingsFixture(win) : nil
        let login = loginMode ? LoginFixture(win, mode: name) : nil
        let logout = logoutMode ? LogoutFixture(win, mode: name) : nil
        if opener == nil && settings == nil && login == nil && logout == nil && name != "missing" { win.orderBack(nil) }
        let independent = name == "multiple" ? secondWindow() : nil
        let floating = name == "reopen-floating" ? auxiliary() : nil
        // 拒绝退出的模式也必须自行结束，不能留下无人清理的进程。
        DispatchQueue.main.asyncAfter(deadline: .now() + 45) { exit(0) }
        withExtendedLifetime((win, opener, settings, login, logout, floating, independent)) { app.run() }
    }

    private static func secondWindow() -> NSWindow {
        let rect = NSRect(x: 80, y: 90, width: 620, height: 480)
        let window = NSWindow(contentRect: rect, styleMask: [.titled, .resizable, .closable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.orderBack(nil)
        return window
    }

    private static func auxiliary() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 20, y: 20, width: 140, height: 80),
                            styleMask: [.titled, .utilityWindow], backing: .buffered, defer: false)
        panel.alphaValue = 0
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.ignoresMouseEvents = true
        panel.orderBack(nil)
        return panel
    }
}
