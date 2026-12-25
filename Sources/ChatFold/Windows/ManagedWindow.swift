import AppKit
import ApplicationServices

@MainActor
final class ManagedWindow: ClientWindow {
    let owner: Instance
    let element: AXUIElement

    init(_ owner: Instance, _ choice: WindowChoice) {
        self.owner = owner
        self.element = choice.element
    }

    var closed: Bool { owner.liveApplication == nil || element.isGone }

    var state: WindowState? { element.windowState }

    private var valid: Bool {
        var pid: pid_t = 0
        return AXIsProcessTrusted() && owner.liveApplication != nil
            && AXUIElementGetPid(element, &pid) == .success && pid == owner.pid
    }

    func apply(_ frame: CGRect) -> Bool {
        guard valid, frame.usable, let old = state, !old.fullScreen, !old.minimized else { return false }
        var size = frame.size
        var point = frame.origin
        if old.frame.size != size {
            guard let value = AXValueCreate(.cgSize, &size), write(kAXSizeAttribute, value) else { return false }
        }
        if old.frame.origin != point {
            guard let value = AXValueCreate(.cgPoint, &point), write(kAXPositionAttribute, value) else {
                return false
            }
        }
        return element.windowFrame?.approximately(frame) == true
    }

    func minimize(_ flag: Bool) async -> Bool {
        guard valid, element.fullScreenState == false else { return false }
        guard write(kAXMinimizedAttribute, flag ? kCFBooleanTrue : kCFBooleanFalse) else { return false }
        // 系统动画结束前 AX 写入已成功，读回的状态可能仍旧或暂时缺失。
        let target = element
        return await Task.detached(priority: .userInitiated) {
            let deadline = ContinuousClock.now + .milliseconds(1500)
            while ContinuousClock.now < deadline {
                if target.read(kAXMinimizedAttribute) as? Bool == flag { return true }
                try? await Task.sleep(for: .milliseconds(35))
            }
            return false
        }.value
    }

    func raise() -> Bool {
        guard valid else { return false }
        let main = element.flag(kAXMainAttribute) == true
        let onlyMain = main && isOnlyWindow
        guard owner.bringToFront() else { return false }
        // 已有唯一主窗口时，激活应用即可。重复写 AXMain 或 AXRaise 会与客户端绘制互相等待。
        if onlyMain { return true }
        if !main && element.canWrite(kAXMainAttribute) { _ = write(kAXMainAttribute, kCFBooleanTrue) }
        return AXUIElementPerformAction(element, kAXRaiseAction as CFString) == .success
    }

    private var isOnlyWindow: Bool {
        let app = AXUIElementCreateApplication(owner.pid)
        AXUIElementSetMessagingTimeout(app, AXUIElement.responseLimit)
        guard let windows = app.read(kAXWindowsAttribute) as? [AXUIElement], windows.count == 1 else { return false }
        return CFEqual(windows[0], element)
    }

    private func write(_ key: String, _ value: CFTypeRef) -> Bool {
        AXUIElementSetAttributeValue(element, key as CFString, value) == .success
    }
}
