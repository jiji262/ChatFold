import AppKit

@MainActor
final class AutomaticDocking {
    struct Target {
        let window: ManagedWindow
        let intent: WindowGroup.Intent
    }

    var railOrigin: () -> CGPoint? = { nil }
    private var check: (() -> Bool)?
    var inProgress: Bool { check != nil }
    func canFinish() -> Bool { check?() ?? true }
    private var exempted: [Instance: AXUIElement] = [:]
    private var failed: [Instance: AXUIElement] = [:]

    func exempt(_ window: ManagedWindow) {
        exempted[window.owner] = window.element
    }

    func selected(_ owner: Instance) {
        exempted[owner] = nil
        failed[owner] = nil
    }

    func retry(_ pid: pid_t) {
        failed = failed.filter { $0.key.pid != pid }
    }

    func next(in desk: Desk, front: pid_t?) -> Target? {
        exempted = exempted.filter { desk.live.contains($0.key) || !$0.key.hasExited }
        failed = failed.filter { desk.live.contains($0.key) }
        let owners = desk.profiles.map(\.instance)
        if let active = owners.first(where: { $0.pid == front }), active != desk.selected,
           let window = candidate(active, in: desk) {
            return Target(window: window, intent: .foreground)
        }
        for owner in owners where owner.pid != front && !desk.attached.contains(owner) {
            if let window = candidate(owner, in: desk) { return Target(window: window, intent: .background) }
        }
        return nil
    }

    private func candidate(_ owner: Instance, in desk: Desk) -> ManagedWindow? {
        guard desk.sessions[owner] == .active, owner.liveApplication?.isHidden == false,
              let windows = desk.choices[owner] else { return nil }
        let matches = windows.filter { $0.chatMain && $0.canDock && !$0.minimized }
        guard matches.count == 1, let choice = matches.first,
              windows.count == 1 || choice.main else { return nil }
        return eligibleWindow(owner, choice: choice, in: desk)
    }

    func eligibleWindow(_ owner: Instance, choice: WindowChoice, in desk: Desk) -> ManagedWindow? {
        guard desk.preferredWindow(owner, in: [choice]) != nil else { return nil }
        if let blocked = exempted[owner], CFEqual(blocked, choice.element) { return nil }
        if let previous = failed[owner], CFEqual(previous, choice.element) { return nil }
        if let bound = desk.group.bound(owner) as? ManagedWindow {
            return CFEqual(bound.element, choice.element) ? bound : nil
        }
        return ManagedWindow(owner, choice)
    }

    func attach(_ target: Target, in desk: Desk, monitor: WorkspaceMonitor) {
        let owner = target.window.owner
        desk.busy = true
        check = { [weak monitor] in
            guard monitor?.canAutoDock == true else { return false }
            return target.intent == .background || owner.liveApplication?.isActive == true
        }
        Task {
            defer {
                check = nil
                desk.finishChange()
            }
            guard desk.canContinue, canFinish(), !desk.closing else { return }
            do {
                let pair = try await desk.group.select(target.window, in: desk.layout, intent: target.intent)
                guard desk.group.active == owner, canFinish() else { return }
                desk.layoutChanged(pair.rail)
                if target.intent == .foreground { monitor.showForClient() }
            } catch is CancellationError {
                // 切换期间发生新的选择，等待下一轮扫描以实际前台为准。
            } catch {
                // 不在每次刷新时反复挪动同一扇被客户端拒绝的窗口。
                failed[owner] = target.window.element
            }
        }
    }
}

extension Desk {
    var layout: DockLayout {
        var result = DockLayout.desktop(compact: compact)
        if preferences.automaticallyDocks { result.railOrigin = automatic.railOrigin() }
        return result
    }
}
