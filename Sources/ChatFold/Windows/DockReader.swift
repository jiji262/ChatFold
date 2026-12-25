import AppKit
import ApplicationServices

enum DockReader {
    static func labels(for targets: Set<Instance>) -> [DockLabel] {
        guard !targets.isEmpty, AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else { return [] }
        let paths = Set(targets.map { $0.app.url.standardizedFileURL.path })
        let root = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(root, AXUIElement.responseLimit)
        let groups = root.read(kAXChildrenAttribute) as? [AXUIElement] ?? []
        let items = groups.flatMap { $0.read(kAXChildrenAttribute) as? [AXUIElement] ?? [] }
        return items.compactMap { item in
            guard item.read(kAXSubroleAttribute) as? String == kAXApplicationDockItemSubrole,
                  let url = item.read(kAXURLAttribute) as? URL,
                  paths.contains(url.standardizedFileURL.path) else { return nil }
            // 状态为空也要保留该项，否则会把多开中的单个数字错误归给某个窗口。
            let text = item.read("AXStatusLabel") as? String ?? ""
            return DockLabel(url: url, label: text)
        }
    }
}
