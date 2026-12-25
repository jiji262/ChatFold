import Foundation
import CoreGraphics
#if !STANDALONE
@testable import ChatFold
#endif

@MainActor
final class FixtureWindow: ClientWindow {
    let owner: Instance
    private var snapshot: WindowState?
    private(set) var stateReads = 0
    private(set) var readsAtRaise = 0
    var state: WindowState? {
        get { stateReads += 1; return snapshot }
        set { snapshot = newValue }
    }
    private var gone = false
    var closed: Bool {
        get { closedReads += 1; return gone }
        set { gone = newValue }
    }
    private(set) var closedReads = 0
    private(set) var raisedFrames: [CGRect] = []
    var canMove = true
    var delay: Duration?
    var repeatedDelay: Duration?
    private var animation: Task<Void, Never>?
    var separatesResize = false
    var screenBottom: CGFloat?
    var clipped = false
    var rebound: Duration?
    var wholePoints = false
    var resumingFrame: CGRect?
    var constrain: ((CGRect) -> CGRect)?
    var acceptsFocus = true
    var attempts = 0

    init(_ owner: Instance, _ value: WindowState) {
        self.owner = owner
        self.snapshot = value
    }

    func apply(_ frame: CGRect) -> Bool {
        attempts += 1
        guard canMove, !closed else { return false }
        if let screenBottom, frame.maxY > screenBottom {
            clipped = true
            state?.frame = CGRect(origin: frame.origin, size: CGSize(width: frame.width, height: screenBottom - frame.minY))
            return false
        }
        if let rebound, let old = state?.frame {
            self.rebound = nil
            Task {
                try? await Task.sleep(for: rebound)
                self.state?.frame = old
            }
        }
        // 微信和 QQ 同时接到缩放与移动时，可能只完成缩放。
        if separatesResize, state?.frame.size != frame.size {
            state?.frame.size = frame.size
            return state?.frame == frame
        }
        if let delay = repeatedDelay ?? delay {
            self.delay = nil
            animation?.cancel()
            animation = Task { [weak self] in
                do { try await Task.sleep(for: delay) } catch { return }
                self?.state?.frame = frame
            }
            return false
        }
        state?.frame = constrain?(frame) ?? frame
        if wholePoints { state?.frame.origin.x = frame.minX.rounded() }
        return true
    }

    func minimize(_ flag: Bool) -> Bool {
        attempts += 1
        guard !closed else { return false }
        state?.minimized = flag
        if !flag, let resumingFrame { state?.frame = resumingFrame }
        return true
    }

    func raise() -> Bool {
        guard acceptsFocus, !closed, let state else { return false }
        readsAtRaise = stateReads
        raisedFrames.append(state.frame)
        return true
    }
}
