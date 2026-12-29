import ApplicationServices
import Foundation

@MainActor
final class WindowWatcher {
    var changed: (() -> Void)?
    private var observer: AXObserver?
    private weak var watching: ManagedWindow?

    func watch(_ window: ManagedWindow?) {
        if let window, watching === window, observer != nil { return }
        watching = window
        let events = [
            kAXWindowMovedNotification, kAXWindowResizedNotification, kAXUIElementDestroyedNotification,
            kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification,
            kAXMovedNotification, kAXResizedNotification,
        ]
        observe(window?.element, pid: window?.owner.pid, events: events)
    }

    func watchOpenings(_ owner: Instance) {
        let app = AXUIElementCreateApplication(owner.pid)
        AXUIElementSetMessagingTimeout(app, AXUIElement.responseLimit)
        observe(app, pid: owner.pid, events: [
            kAXWindowCreatedNotification, kAXMainWindowChangedNotification, kAXWindowDeminiaturizedNotification
        ])
    }

    private func observe(_ element: AXUIElement?, pid: pid_t?, events: [String]) {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            self.observer = nil
        }
        guard let element, let pid else { return }
        var created: AXObserver?
        let callback: AXObserverCallback = { source, _, _, context in
            guard let context else { return }
            // 回调源只挂在主线程，取消时先从同一个循环摘除。
            let watcher = Unmanaged<WindowWatcher>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated {
                guard watcher.observer === source else { return }
                watcher.changed?()
            }
        }
        guard AXObserverCreate(pid, callback, &created) == .success, let created else { return }
        observer = created
        let context = Unmanaged.passUnretained(self).toOpaque()
        for event in events {
            AXObserverAddNotification(created, element, event as CFString, context)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
    }

    deinit {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
    }
}
