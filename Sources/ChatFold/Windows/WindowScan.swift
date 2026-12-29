import AppKit
@preconcurrency import ApplicationServices

struct WindowChoice: Sendable {
    let element: AXUIElement
    let frame: CGRect
    let main: Bool
    let minimized: Bool
    let fullscreen: Bool
    let resizable: Bool
    var chatMain = false

    var canDock: Bool {
        resizable && !fullscreen &&
        frame.width >= DockLayout.minimum.width && frame.height >= DockLayout.minimum.height
    }

    var displayTitle: String {
        let label = main ? "主窗口" : "窗口"
        return "\(label) · \(Int(frame.width)) × \(Int(frame.height))"
    }
}

enum WindowScan {
    static func choices(for owner: Instance, identifyMain: Bool = false) -> [WindowChoice] {
        guard AXIsProcessTrusted(), owner.liveApplication != nil else { return [] }
        let app = AXUIElementCreateApplication(owner.pid)
        AXUIElementSetMessagingTimeout(app, AXUIElement.responseLimit)
        guard let windows = app.read(kAXWindowsAttribute) as? [AXUIElement] else { return [] }
        var choices = windows.compactMap(choice)
        if identifyMain {
            for index in choices.indices where choices[index].canDock && !choices[index].minimized {
                choices[index].chatMain = matchesMainTitle(choices[index].element, kind: owner.app.kind)
            }
        }
        return choices.sorted { left, right in
            if left.canDock != right.canDock { return left.canDock }
            if left.main != right.main { return left.main }
            return left.frame.width * left.frame.height > right.frame.width * right.frame.height
        }
    }

    // 独立会话也可能成为 AXMain。只对照客户端固定标题，不保存标题或遍历聊天内容。
    private static func matchesMainTitle(_ window: AXUIElement, kind: ClientKind) -> Bool {
        guard let title = window.read(kAXTitleAttribute) as? String else { return false }
        switch kind {
        case .wechat: return ["微信", "WeChat", "Weixin"].contains(title)
        case .qq: return title == "QQ"
        }
    }

    private static func choice(_ window: AXUIElement) -> WindowChoice? {
        AXUIElementSetMessagingTimeout(window, AXUIElement.responseLimit)
        guard window.read(kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
              window.flag(kAXModalAttribute) != true, let state = window.windowState else { return nil }
        return WindowChoice(
            element: window, frame: state.frame,
            main: window.flag(kAXMainAttribute) == true, minimized: state.minimized,
            fullscreen: state.fullScreen,
            resizable: window.canWrite(kAXPositionAttribute) && window.canWrite(kAXSizeAttribute)
        )
    }
}

extension WindowChoice: Equatable {
    static func == (lhs: WindowChoice, rhs: WindowChoice) -> Bool {
        CFEqual(lhs.element, rhs.element) && lhs.frame == rhs.frame && lhs.main == rhs.main &&
        lhs.minimized == rhs.minimized && lhs.fullscreen == rhs.fullscreen &&
        lhs.resizable == rhs.resizable && lhs.chatMain == rhs.chatMain
    }
}
