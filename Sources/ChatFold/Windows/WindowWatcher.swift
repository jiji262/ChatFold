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
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            self.observer = nil
        }
        guard let window else { return }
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
        guard AXObserverCreate(window.owner.pid, callback, &created) == .success, let created else { return }
        observer = created
        let events = [
            kAXWindowMovedNotification, kAXWindowResizedNotification, kAXUIElementDestroyedNotification,
            kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification,
            kAXMovedNotification, kAXResizedNotification,
        ]
        let context = Unmanaged.passUnretained(self).toOpaque()
        for event in events {
            AXObserverAddNotification(created, window.element, event as CFString, context)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
    }

    deinit {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
    }
}
