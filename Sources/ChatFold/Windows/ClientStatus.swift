import AppKit
import ApplicationServices

enum ClientStatus {
    static func item(_ app: AXUIElement, owner: Instance) -> AXUIElement? {
        guard let raw = app.read(kAXExtrasMenuBarAttribute), CFGetTypeID(raw) == AXUIElementGetTypeID()
        else { return nil }
        let bar = raw as! AXUIElement
        AXUIElementSetMessagingTimeout(bar, AXUIElement.responseLimit)
        guard let items = bar.read(kAXChildrenAttribute) as? [AXUIElement],
              items.count == 1, let item = items.first else { return nil }
        AXUIElementSetMessagingTimeout(item, AXUIElement.responseLimit)
        var pid: pid_t = 0
        guard AXUIElementGetPid(item, &pid) == .success, pid == owner.pid,
              item.read(kAXRoleAttribute) as? String == kAXMenuBarItemRole else { return nil }
        return item
    }

    static func numbers(for instances: [Instance]) -> [Instance: String] {
        guard AXIsProcessTrusted() else { return [:] }
        var result: [Instance: String] = [:]
        for owner in instances where owner.liveApplication != nil {
            let app = AXUIElementCreateApplication(owner.pid)
            AXUIElementSetMessagingTimeout(app, AXUIElement.responseLimit)
            guard let title = item(app, owner: owner)?.read(kAXTitleAttribute) as? String else { continue }
            let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if text == "0" || Unread(text) != nil { result[owner] = text }
        }
        return result
    }
}
