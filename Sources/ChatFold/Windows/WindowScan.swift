import AppKit
@preconcurrency import ApplicationServices

struct WindowChoice: Sendable {
    let element: AXUIElement
    let frame: CGRect
    let main: Bool
    let minimized: Bool
    let fullscreen: Bool
    let resizable: Bool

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
    static func choices(for owner: Instance) -> [WindowChoice] {
        guard AXIsProcessTrusted(), owner.liveApplication != nil else { return [] }
        let app = AXUIElementCreateApplication(owner.pid)
        AXUIElementSetMessagingTimeout(app, AXUIElement.responseLimit)
        guard let windows = app.read(kAXWindowsAttribute) as? [AXUIElement] else { return [] }
        return windows.compactMap(choice).sorted { left, right in
            if left.canDock != right.canDock { return left.canDock }
            if left.main != right.main { return left.main }
            return left.frame.width * left.frame.height > right.frame.width * right.frame.height
        }
    }

    // 不读取标题、昵称或聊天文本，只探测窗口级属性。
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
        lhs.minimized == rhs.minimized && lhs.fullscreen == rhs.fullscreen && lhs.resizable == rhs.resizable
    }
}
