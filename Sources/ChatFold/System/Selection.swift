import AppKit

enum Travel {
    static func next(in items: [Instance], after current: Instance?, step: Int) -> Instance? {
        guard let current, let index = items.firstIndex(of: current) else {
            return step < 0 ? items.last : items.first
        }
        return items[(index + items.count + step.signum()) % items.count]
    }
}

extension Desk {
    private static let reopenTimeout = Duration.milliseconds(1200)
    private static let reopenInterval = Duration.milliseconds(35)

    var nextUnread: Instance? {
        // 无法贴合的窗口仍可能有未读。下一次继续轮换，用户仍可点账号重试。
        let failed = failedSelection?.instance
        let cursor = requested ?? failed.flatMap { unread[$0] != nil ? $0 : nil } ?? selected
        return BadgeMap.next(profiles.map(\.instance), counts: unread, after: cursor)
    }

    func openUnread() {
        guard let target = nextUnread else { return inform("暂无未读消息") }
        select(target)
    }

    func cycle(_ step: Int) {
        let available = profiles.map(\.instance).filter {
            !trusted || attached.contains($0) || (choices[$0]?.isEmpty == true && sessions[$0] != .login) ||
                preferredWindow($0)?.canDock == true
        }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let failed = failedSelection?.front == front ? failedSelection?.instance : nil
        let current = requested ?? failed ?? available.first { $0.pid == front } ?? selected
        guard let target = Travel.next(in: available, after: current, step: step) else {
            return inform("暂无可切换的窗口")
        }
        select(target)
    }

    func select(_ instance: Instance, specific: WindowChoice? = nil) {
        guard !quitting else { return }
        guard live.contains(instance), instance.liveApplication != nil else {
            refresh()
            return inform("这个客户端已退出，请选择其他账号")
        }
        if busy { return queueSelection(instance, specific: specific) }
        guard trusted else { return activate(instance) }
        if failedSelection != nil { clearNotice(); failedSelection = nil }
        let resuming = lastClosed == instance && specific == nil
        if !resuming { lastClosed = nil }
        busy = true
        switchingTo = instance
        Task { await performSelection(instance, specific: specific, resuming: resuming) }
    }

    private func queueSelection(_ owner: Instance, specific: WindowChoice?) {
        // 允许重开后立刻改选。解除贴合和退出还原时不能接管新窗口。
        if closing || automatic.inProgress { pendingSelection = (owner, specific); return }
        guard let switchingTo else { return }
        pendingSelection = switchingTo == owner && specific == nil ? nil : (owner, specific)
    }

    private func performSelection(_ instance: Instance, specific: WindowChoice?, resuming: Bool) async {
        defer {
            // 恢复任务还没执行就再次关窗时，保留上次账号给下一次打开。
            if resuming && !closing { lastClosed = nil }
            finishChange()
        }
        guard canContinue, !closing else { return }
        guard let target = await resolve(instance, specific: specific, resuming: resuming), canContinue else {
            if canContinue && !closing && !resuming { rememberFailure(instance) }
            return
        }
        if specific != nil, !(await group.release(instance, in: layout)) {
            return inform("原窗口暂时无法还原，请稍后重试")
        }
        guard canContinue else { return }
        // 在客户端忙于前台绘制之前注册窗口事件，失败或改选时由 finishChange 重新对齐。
        watcher.watch(target as? ManagedWindow)
        do {
            let pair = try await group.select(target, in: layout)
            automatic.selected(instance)
            layoutChanged(pair.rail)
        } catch {
            guard canContinue, !closing else { return }
            rememberFailure(instance)
            inform((error as? DockIssue)?.message ?? "切换失败，请重试")
        }
    }

    private func rememberFailure(_ owner: Instance) {
        // 下一次快捷键从失败项后面继续，手动选账号时仍能直接重试。
        failedSelection = (owner, NSWorkspace.shared.frontmostApplication?.processIdentifier)
    }

    private func resolve(_ instance: Instance, specific: WindowChoice?, resuming: Bool) async -> ClientWindow? {
        if specific == nil, let bound = group.bound(instance), !bound.closed { return bound }
        var picked = specific ?? preferredWindow(instance)
        if resuming || (specific == nil && (picked == nil || picked?.element.isGone == true)) {
            picked = await reopen(instance, resuming: resuming)
        }
        guard let picked, canContinue else { return nil }
        guard picked.canDock else {
            activate(instance)
            inform(picked.fullscreen ? "退出全屏后可贴合侧栏" : "请打开可调整大小的聊天主窗口")
            return nil
        }
        return ManagedWindow(instance, picked)
    }

    private func reopen(_ owner: Instance, resuming: Bool) async -> WindowChoice? {
        // 已在另一桌面打开时不能再次点击菜单栏图标，否则可能会关掉主窗口。
        if !resuming, let existing = await Task.detached(priority: .userInitiated, operation: {
            WindowScan.chatOnAnotherSpace(for: owner)
        }).value { return existing }
        let outcome = await Task.detached(priority: .userInitiated) {
            await WindowReopener.request(owner) { self.canContinue && !self.closing }
        }.value
        guard canContinue, !closing || outcome == .requested else { return nil }
        // 用户可能还留着独立会话。自动恢复不能拿另一扇现有窗口顶替刚关闭的主窗口。
        if resuming && (outcome == .existing || outcome == .unavailable) { return nil }
        if outcome == .missingControl, !(await WindowReopener.openUnique(owner)) {
            inform("找不到该账号的菜单栏图标，请从程序坞打开对应窗口")
            return nil
        }
        return await waitForWindow(owner, existing: outcome == .existing)
    }

    private func waitForWindow(_ owner: Instance, existing: Bool) async -> WindowChoice? {
        let deadline = ContinuousClock.now + Self.reopenTimeout
        while canContinue && ContinuousClock.now < deadline {
            let found = await Task.detached(priority: .userInitiated) { WindowScan.choices(for: owner) }.value
            if let first = preferredWindow(owner, in: found) { return first }
            if !found.isEmpty && existing {
                inform("仅有独立窗口，请打开主窗口或在账号菜单中指定贴合窗口")
                return nil
            }
            if existing || owner.liveApplication == nil { break }
            try? await Task.sleep(for: Self.reopenInterval)
        }
        if canContinue { inform("未找到可切换的主窗口，请从程序坞打开对应账号") }
        return nil
    }

    func finishChange() {
        if closing {
            switchingTo = nil
            return beginClosing()
        }
        let pending = pendingSelection
        if pending != nil { pendingSelection = nil }
        if switchingTo != nil { switchingTo = nil }
        reflectGroup(rebind: true)
        busy = false
        if let pending { select(pending.instance, specific: pending.specific) }
        if !busy && !quitting { refresh() }
    }

    func closeAttachedWindows() {
        pendingSelection = nil
        resumeRequested = false
        guard trusted, !quitting, !closing else { return }
        closing = true
        // 异步切换完成后由 finishChange 接管，避免一边关窗一边重新置前。
        if !busy { beginClosing() }
    }

    private func beginClosing() {
        busy = true
        watcher.watch(nil)
        let current = group.active
        let targets = group.members.subtracting(group.unconfirmed).compactMap { id in
            (group.bound(id) as? ManagedWindow).map(WindowCloser.init)
        }
        Task {
            let closed = await WindowCloser.close(targets)
            didClose(closed)
            if let current { lastClosed = closed.first { $0.owner == current }?.owner }
            closing = false
            if resumeRequested { resumeAfterClose() }
            finishChange()
        }
    }

    func resumeAfterClose() {
        if closing { resumeRequested = true; return }
        // 重复的 Dock 显示事件不能把正在执行的自动恢复变成一次普通选中。
        guard let owner = lastClosed, switchingTo != owner else { return }
        guard trusted, !quitting, pendingSelection == nil, live.contains(owner) else {
            lastClosed = nil
            return
        }
        if busy { pendingSelection = (owner, nil) }
        else { select(owner) }
    }

    func detach(_ id: Instance) {
        guard !busy else { return }
        busy = true
        Task {
            let window = group.bound(id) as? ManagedWindow
            let restored = await group.release(id, in: layout)
            if restored, let window { automatic.exempt(window) }
            finishChange()
            inform(restored ? "已解除贴合并还原窗口" : "还原失败，请退出全屏并重试")
        }
    }

    @discardableResult
    func restoreAll() async -> Int {
        guard !busy else { return group.members.count }
        busy = true
        watcher.watch(nil)
        let windows = group.members.compactMap { group.bound($0) as? ManagedWindow }
        let failures = await group.restoreAll(in: layout)
        for window in windows where !group.members.contains(window.owner) { automatic.exempt(window) }
        finishChange()
        return failures
    }

    func activateOnly(_ id: Instance) {
        if let choice = choices[id]?.first(where: \.chatMain) {
            automatic.exempt(ManagedWindow(id, choice))
        }
        activate(id)
    }

    func activate(_ id: Instance) {
        guard id.bringToFront() else {
            if trusted { return inform("无法唤起应用，请打开主窗口") }
            Task {
                if !(await WindowReopener.openUnique(id)) {
                    inform("请授权辅助功能以准确切换到这个账号")
                }
            }
            return
        }
        if trusted && choices[id]?.isEmpty == true {
            inform("已唤起应用，请从客户端打开主窗口")
        }
    }
}

extension DockIssue {
    var message: String {
        switch self {
        case .unavailable: return "窗口暂时不可用，请刷新"
        case .fullscreen: return "请先退出全屏"
        case .noRoom: return "空间不足，请收起侧栏"
        case .rejected: return "窗口暂时无法调整，请检查辅助功能权限或窗口大小"
        case .focus: return "未能切换到目标窗口，请重试"
        case .busy: return "正在切换窗口"
        }
    }
}
