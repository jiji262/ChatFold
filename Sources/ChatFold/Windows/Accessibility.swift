import AppKit
import Darwin
import ApplicationServices

extension AXUIElement {
    static let responseLimit: Float = 0.18

    func read(_ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(self, attribute as CFString, &value)
        return status == .success ? value : nil
    }

    func canWrite(_ name: String) -> Bool {
        var writable = DarwinBoolean(false)
        let result = AXUIElementIsAttributeSettable(self, name as CFString, &writable)
        return result == .success && writable.boolValue
    }

    func flag(_ name: String) -> Bool? { read(name) as? Bool }

    var fullScreenState: Bool? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(self, "AXFullScreen" as CFString, &value)
        if status == .attributeUnsupported { return false }
        guard status == .success else { return nil }
        return value as? Bool
    }

    var windowFrame: CGRect? {
        frame(position: read(kAXPositionAttribute), size: read(kAXSizeAttribute))
    }

    // 切换时一次跨进程读出同一窗口的四个状态，老客户端不支持批量读取时回退。
    var windowState: WindowState? {
        let names = [kAXPositionAttribute, kAXSizeAttribute, kAXMinimizedAttribute, "AXFullScreen"]
        var attributes: CFArray?
        let status = AXUIElementCopyMultipleAttributeValues(self, names as CFArray, [], &attributes)
        if status == .success, let values = attributes as? [AnyObject], values.count == names.count,
           let frame = frame(position: values[0], size: values[1]), let minimized = values[2] as? Bool,
           let fullscreen = values[3] as? Bool {
            return WindowState(frame: frame, minimized: minimized, fullScreen: fullscreen)
        }
        guard status == .success || status == .notImplemented, let frame = windowFrame,
              let minimized = flag(kAXMinimizedAttribute), let fullscreen = fullScreenState else { return nil }
        return WindowState(frame: frame, minimized: minimized, fullScreen: fullscreen)
    }

    private func frame(position: CFTypeRef?, size: CFTypeRef?) -> CGRect? {
        var origin = CGPoint.zero
        var dimensions = CGSize.zero
        guard let position, let size, CFGetTypeID(position) == AXValueGetTypeID(),
              CFGetTypeID(size) == AXValueGetTypeID(),
              AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else { return nil }
        let frame = CGRect(origin: origin, size: dimensions)
        return frame.usable ? frame : nil
    }

    var isGone: Bool {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(self, kAXRoleAttribute as CFString, &value)
        return result == .invalidUIElement
    }
}

extension NSRunningApplication {
    // 直接运行可执行文件时 launchDate 可能为空。仅查询进程的启动时间。
    var instanceStart: TimeInterval? {
        Self.start(of: processIdentifier) ?? launchDate?.timeIntervalSince1970
    }

    static func start(of pid: pid_t) -> TimeInterval? {
        var data = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        let returned = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &data, size)
        guard returned == size, data.pbi_start_tvsec > 0 else { return nil }
        let microsPerSecond = 1_000_000.0
        return Double(data.pbi_start_tvsec) + Double(data.pbi_start_tvusec) / microsPerSecond
    }

    func instance(of app: ClientApp) -> Instance? {
        instanceStart.map { Instance(app: app, pid: processIdentifier, born: $0) }
    }
}

extension Instance {
    @MainActor
    func bringToFront() -> Bool {
        guard let app = liveApplication else { return false }
        if app.isActive { return true }
        // 侧栏不抢焦点。普通 Dock 应用在后台时，系统可能拒绝 AppKit 的激活请求。
        if AXIsProcessTrusted() {
            let client = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(client, AXUIElement.responseLimit)
            let result = AXUIElementSetAttributeValue(client, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            if result == .success || app.isActive { return true }
        }
        guard !app.isTerminated else { return false }
        if NSApp.isActive { NSApp.yieldActivation(to: app) }
        return app.activate(options: [])
    }

    // 同路径的其他进程启动或退出时，系统的应用列表会短暂漏掉仍在运行的进程。
    // 退出和删除账号以内核中的进程为准，不能把漏掉当成已退出。
    var hasExited: Bool {
        guard pid > 0 else { return true }
        // 重启后旧 PID 可能落到系统进程上，它的启动时间读不到，再看是不是同一个应用。
        guard let start = NSRunningApplication.start(of: pid) else { return liveApplication == nil }
        return start != born
    }

    var liveApplication: NSRunningApplication? {
        guard let running = NSRunningApplication(processIdentifier: pid), !running.isTerminated,
              running.instanceStart == born,
              running.bundleURL?.standardizedFileURL.path == app.url.standardizedFileURL.path
        else { return nil }
        return running
    }
}
