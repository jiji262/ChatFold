import CoreGraphics
import Foundation

struct WindowState: Equatable {
    var frame: CGRect
    var minimized = false
    var fullScreen = false
}

@MainActor
protocol ClientWindow: AnyObject {
    var owner: Instance { get }
    var state: WindowState? { get }
    var closed: Bool { get }
    func apply(_ frame: CGRect) -> Bool
    func minimize(_ flag: Bool) async -> Bool
    func raise() -> Bool
}

enum DockIssue: Error {
    case unavailable, fullscreen, noRoom, rejected, focus, busy
}

@MainActor
final class WindowGroup {
    enum Intent { case manual, foreground, background }

    private(set) var active: Instance?
    var minimizePrevious = false
    var activationAllowed: () -> Bool = { true }
    private(set) var busy = false

    private struct Lease {
        let window: ClientWindow
        let original: WindowState
        var manuallySelected = false
    }

    private(set) var unconfirmed: Set<Instance> = []
    private var attached: [Instance: Lease] = [:]
    private(set) var slot: CGRect?

    var members: Set<Instance> { Set(attached.keys) }

    func bound(_ owner: Instance) -> ClientWindow? { attached[owner]?.window }
    func manuallySelected(_ owner: Instance) -> Bool { attached[owner]?.manuallySelected == true }

    func select(_ candidate: ClientWindow, in layout: DockLayout, intent: Intent = .manual) async throws -> Pair {
        guard !busy else { throw DockIssue.busy }
        let id = candidate.owner
        let target = try resolve(candidate)
        busy = true
        defer { busy = false }
        guard let before = target.state else { throw DockIssue.unavailable }
        guard !before.fullScreen else { throw DockIssue.fullscreen }
        guard intent == .manual || !before.minimized else { throw DockIssue.unavailable }
        guard let pair = layout.placement(for: before.frame, slot: slot) else { throw DockIssue.noRoom }
        let placement = WindowPlacement(target: pair.client, layout: layout)
        let attempt = Lease(window: target, original: before)
        let actual = try await position(attempt, placement: placement, intent: intent)
        unconfirmed.remove(id)
        // 等待期间可能已改选或退出。保留几何快照供还原，不再修改焦点和选中状态。
        guard activationAllowed() else { throw CancellationError() }
        if intent == .manual { attached[id]?.manuallySelected = true }
        if intent == .background && active != nil { return pair }
        if minimizePrevious, let active, active != id { await minimizePreviousIfSafe(active) }
        active = id
        return remember(actual, in: layout)
    }

    private func position(_ attempt: Lease, placement: WindowPlacement, intent: Intent) async throws -> CGRect {
        let target = attempt.window
        let id = target.owner
        let before = attempt.original
        let isNew = attached[id] == nil
        if isNew { attached[id] = attempt }
        do {
            if intent == .manual {
                return try await place(target, before: before, placement: placement)
            }
            return try await placeSilently(target, before: before, placement: placement)
        } catch {
            if intent != .manual && target.state?.minimized == true {
                // 吸附途中用户按下了 ⌘M，保留还原信息，不擅自展开窗口。
                unconfirmed.insert(id)
                throw CancellationError()
            }
            let reverted = await restore(target, to: before, in: placement.layout)
            if (error as? DockIssue) == .rejected || !reverted {
                unconfirmed.insert(id)
            } else if isNew {
                forget(id)
            }
            throw error
        }
    }

    // 系统已完成前台切换，自动吸附只调整几何位置，不能把焦点从其他应用抢回来。
    private func placeSilently(_ window: ClientWindow, before: WindowState,
                               placement: WindowPlacement) async throws -> CGRect {
        if before.frame == placement.target { return before.frame }
        guard await placement.apply(to: window), let frame = window.state?.frame else { throw DockIssue.rejected }
        return frame
    }

    private func resolve(_ candidate: ClientWindow) throws -> ClientWindow {
        // 已贴合时只查询目标，其他窗口的清理留给常规扫描。
        if let existing = bound(candidate.owner), !existing.closed { return existing }
        forgetClosed()
        guard !candidate.closed else { throw DockIssue.unavailable }
        return candidate
    }

    private func place(_ window: ClientWindow, before: WindowState, placement: WindowPlacement) async throws -> CGRect {
        if before.minimized, !(await window.minimize(false)) { throw DockIssue.rejected }
        let needsPlacement = before.minimized || before.frame != placement.target
        var raised = false
        var actual = before.frame
        if needsPlacement {
            let placed = await placement.apply(to: window) {
                if !raised && self.activationAllowed() { raised = window.raise() }
            }
            guard placed else { throw DockIssue.rejected }
            actual = window.state?.frame ?? placement.target
        }
        if activationAllowed(), !raised, !window.raise() { throw DockIssue.focus }
        return actual
    }

    private func minimizePreviousIfSafe(_ id: Instance) async {
        guard let window = bound(id), let state = window.state,
              !state.fullScreen, !state.minimized else { return }
        _ = await window.minimize(true)
    }

    private func restore(_ window: ClientWindow, to original: WindowState, in layout: DockLayout) async -> Bool {
        if window.closed { return true }
        guard let current = window.state, !current.fullScreen else { return false }
        let mustShow = current.minimized && (!original.minimized || current.frame != original.frame)
        if mustShow, !(await window.minimize(false)) { return false }
        var positioned = !mustShow && current.frame == original.frame
        if !positioned {
            positioned = await WindowPlacement(target: original.frame, layout: layout).apply(to: window)
        }
        guard let updated = window.state, !updated.fullScreen else { return false }
        if updated.minimized == original.minimized { return positioned }
        let changed = await window.minimize(original.minimized)
        return changed && positioned
    }

    @discardableResult
    func release(_ id: Instance, in layout: DockLayout) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        guard let lease = attached[id] else { return true }
        var original = lease.original
        original.frame = layout.restore(original.frame)
        guard await restore(lease.window, to: original, in: layout) else { return false }
        forget(id)
        return true
    }

    func restoreAll(in layout: DockLayout) async -> Int {
        for id in members { await release(id, in: layout) }
        return attached.count
    }

    func forget(_ id: Instance) {
        attached[id] = nil
        unconfirmed.remove(id)
        if active == id { active = nil }
        if attached.isEmpty { slot = nil }
    }

    func forgetClosed() {
        guard !busy else { return }
        for id in members where bound(id)?.closed == true { forget(id) }
    }

    private func remember(_ frame: CGRect, in layout: DockLayout) -> Pair {
        slot = frame
        return Pair(rail: layout.rail(for: frame), client: frame)
    }

    func follow(in layout: DockLayout, constrain: Bool = true) -> Pair? {
        guard !busy, let active, let window = bound(active), let state = window.state,
              !state.minimized, !state.fullScreen else { return nil }
        if constrain, let pair = layout.pair(for: state.frame), pair.client != state.frame {
            guard window.apply(pair.client) else { return nil }
            return remember(window.state?.frame ?? pair.client, in: layout)
        }
        return remember(state.frame, in: layout)
    }

    func drag(to point: CGPoint, in layout: DockLayout) -> Pair? {
        guard !busy, let active, let window = bound(active), let state = window.state,
              !state.minimized, !state.fullScreen,
              let pair = layout.movingRail(to: point, client: state.frame) else { return nil }
        guard pair.client == state.frame || window.apply(pair.client) else { return nil }
        return remember(window.state?.frame ?? pair.client, in: layout)
    }
}

@MainActor
struct WindowPlacement {
    let target: CGRect
    let layout: DockLayout
    private static let adjustmentLimit = 4
    private static let sampleInterval = Duration.milliseconds(80)
    private static let transitionInterval = Duration.milliseconds(240)
    private static let adjustmentTimeout = Duration.milliseconds(800)

    func apply(to window: ClientWindow, onTarget: (() -> Void)? = nil) async -> Bool {
        var resizeNext: Bool?
        var stalled = false
        for _ in 0..<Self.adjustmentLimit {
            guard !window.closed, let current = window.state, !current.minimized, !current.fullScreen else {
                return false
            }
            let step = nextFrame(current.frame, resizeNext: &resizeNext)
            if step != current.frame { adjust(window, to: step, onTarget: onTarget) }
            guard let actual = await settled(window, from: current.frame) else { return false }
            if actual == target { return true }
            // 一次回弹仍须纠偏；换序后仍无法改善时才接受像素取整误差。
            if stalled && actual == current.frame { return actual.approximately(target) }
            stalled = actual == current.frame
        }
        return false
    }

    private func nextFrame(_ current: CGRect, resizeNext: inout Bool?) -> CGRect {
        // AXSize 和 AXPosition 连续写入会互相打断，先选在屏幕内能完成的一步。
        let preferSize = resizeNext ?? canResizeHere(current)
        let resize = current.size != target.size && (preferSize || current.origin == target.origin)
        resizeNext = !resize
        return resize ? CGRect(origin: current.origin, size: target.size)
                      : CGRect(origin: target.origin, size: current.size)
    }

    private func adjust(_ window: ClientWindow, to step: CGRect, onTarget: (() -> Void)?) {
        // 最后一步已精确读回时先置前，仍等动画稳定后再提交选中状态。
        guard window.apply(step), step == target, let onTarget, window.state == WindowState(frame: target)
        else { return }
        onTarget()
    }

    private func canResizeHere(_ frame: CGRect) -> Bool {
        let enlarged = CGRect(origin: frame.origin, size: target.size)
        return layout.bestArea(for: frame)?.contains(enlarged) == true
    }

    // 动画期间 AX 可能短暂报告目标值，等两次读回一致再继续调整或提交。
    private func settled(_ window: ClientWindow, from start: CGRect) async -> CGRect? {
        let begin = ContinuousClock.now
        let deadline = begin + Self.adjustmentTimeout
        var previous: CGRect?
        var moved = false
        while ContinuousClock.now < deadline {
            do { try await Task.sleep(for: Self.sampleInterval) } catch { return nil }
            guard !window.closed else { return nil }
            guard let state = window.state else { previous = nil; continue }
            guard !state.minimized, !state.fullScreen else { return nil }
            // 仍停在起点时可能尚未开始动画，提前重发会使动画从头开始。
            moved = moved || state.frame != start
            let stable = state.frame == previous
            previous = state.frame
            guard stable else { continue }
            if state.frame == target { return state.frame }
            let now = ContinuousClock.now
            guard now >= begin + Self.transitionInterval else { continue }
            if moved || state.frame.approximately(target) || now >= deadline { return state.frame }
        }
        return nil
    }
}
