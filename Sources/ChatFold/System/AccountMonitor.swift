import AppKit

@MainActor
final class AccountMonitor {
    private var task: Task<Void, Never>?
    private var lastAttempt: [Instance: ContinuousClock.Instant] = [:]
    private let retry = Duration.seconds(12)
    // 刚登录时昵称可能晚几秒才加载，没核对完之前要勤看几次。
    private let checkRetry = Duration.seconds(2)

    func stop() {
        task?.cancel()
        task = nil
        lastAttempt = [:]
    }

    func inspect(_ desk: Desk, canCapture: () -> Bool = CGPreflightScreenCaptureAccess) {
        guard desk.trusted, task == nil else { return }
        let live = desk.live
        lastAttempt = lastAttempt.filter { live.contains($0.key) }
        let candidates = desk.profiles.filter {
            $0.instance.app.kind == .qq && desk.sessions[$0.instance] != .login &&
                desk.preferredWindow($0.instance) != nil
        }
        guard !candidates.isEmpty else { return }
        let pictures = desk.preferences.matchQQProfiles == true && canCapture()
        let targets = candidates.filter { row in
            let owner = row.instance
            // 没记过昵称或刚重新登录的账号也读一次，用来核对是谁。
            guard !row.customized || pictures || row.nickname == nil || desk.unverified.contains(owner)
            else { return false }
            let settled = row.identified && !desk.unverified.contains(owner)
            if let last = lastAttempt[owner], last + (settled ? retry : checkRetry) > .now { return false }
            guard let existing = desk.observed[owner] else { return true }
            return pictures && existing.avatar == nil
        }.map(\.instance)
        guard !targets.isEmpty else { return }
        for owner in targets { lastAttempt[owner] = .now }
        task = Task { [weak self, weak desk] in
            let found = await Self.profiles(targets, pictures: pictures)
            guard let self, !Task.isCancelled else { return }
            self.task = nil
            guard let desk, desk.live == live, !pictures || desk.preferences.matchQQProfiles == true else { return }
            desk.observeAccounts(found)
        }
    }

    private nonisolated static func profiles(_ targets: [Instance], pictures: Bool) async -> [Instance: AccountDetails] {
        var found: [Instance: AccountDetails] = [:]
        for owner in targets {
            guard !Task.isCancelled, let header = QQHeader.find(owner) else { continue }
            let details = pictures ? try? await ClientProfile.recognize(header) : nil
            found[owner] = details ?? AccountDetails(name: header.name)
        }
        return found
    }
}
