import AppKit
import Combine

enum DeskAction {
    case close, settings, launch, add(ClientKind), permission, showInFinder
    case edit(UUID), options(UUID)
    case login(UUID), logout(UUID), delete(UUID)
}

@MainActor
final class Desk: ObservableObject {
    @Published private(set) var profiles: [Profile] = []
    @Published private(set) var trusted: Bool
    @Published private var limited = false
    @Published private(set) var preferences: Preferences
    @Published private(set) var choices: [Instance: [WindowChoice]] = [:]
    @Published private(set) var pendingRestore: Set<Instance> = []
    @Published private(set) var attached: Set<Instance> = []
    @Published private(set) var unread: [Instance: Unread] = [:]
    @Published private(set) var observed: [Instance: AccountDetails] = [:]
    @Published private(set) var sessions: [Instance: Session] = [:]
    @Published private(set) var selected: Instance?
    @Published private(set) var notice: String?
    @Published var accountActivity: String?
    var busy = false
    var quitting = false
    var closing = false
    var resumeRequested = false
    // 登录窗口里可以换账号，读到昵称前不能确定进程属于谁。
    var unverified: Set<Instance> = []
    var lastClosed: Instance?
    var failedSelection: (instance: Instance, front: pid_t?)?
    @Published var switchingTo: Instance?
    @Published var pendingSelection: (instance: Instance, specific: WindowChoice?)?

    let group = WindowGroup()
    let automatic = AutomaticDocking()
    let watcher = WindowWatcher()
    let accounts = AccountMonitor()
    private let storage: PreferencesFile
    private var messageTask: Task<Void, Never>?
    private var running: [Instance] = []
    private var independent: [Instance: [AXUIElement]] = [:]
    private var writeError = false
    var action: (DeskAction) -> Void = { _ in }
    var layoutChanged: (CGRect?) -> Void = { _ in }
    var refresh: () -> Void = {}

    var needsWelcome: Bool { !trusted && !limited }
    var requested: Instance? { pendingSelection?.instance ?? switchingTo }
    var canContinue: Bool { pendingSelection == nil && !quitting && trusted }
    var compact: Bool { preferences.compact && !needsWelcome }
    var live: Set<Instance> { Set(running) }

    init(storage: PreferencesFile = .standard, trusted: Bool = AXIsProcessTrusted()) {
        self.trusted = trusted
        self.storage = storage
        do { preferences = try storage.read() }
        catch {
            preferences = Preferences()
            writeError = true
        }
        recheckAll()
        group.minimizePrevious = preferences.minimizePrevious
        group.activationAllowed = { [weak self] in
            guard let self else { return false }
            return self.canContinue && !self.closing && self.automatic.canFinish()
        }
        if writeError { inform("旧设置无法读取，已暂停保存") }
    }

    func syncInstances(_ instances: [Instance]) {
        if !unread.isEmpty && running != instances {
            let changed = Set(live.symmetricDifference(instances).map(\.app))
            unread = unread.filter { !changed.contains($0.key.app) }
        }
        running = instances
        if !Set(observed.keys).isSubset(of: live) { observed = observed.filter { live.contains($0.key) } }
        var roster = preferences.roster
        roster.verify(observed.filter { unverified.contains($0.key) }, live: live)
        unverified.subtract(observed.keys)
        let separated = roster != preferences.roster
        var rows = roster.synchronize(instances)
        let beforeMatching = roster
        recognize(&roster)
        if roster != beforeMatching { rows = roster.synchronize(instances) }
        if rows != profiles { profiles = rows }
        // 普通发现只在内存建档。已存标识一旦出现多开，立即持久化这一事实。
        let changedGroups = roster.sharedApps != preferences.roster.sharedApps
        if separated || roster != beforeMatching ||
            (changedGroups && preferences.roster.records.contains(where: \.customized)) {
            change { $0.roster = roster }
        } else if roster != preferences.roster {
            preferences.roster = roster
        }
        if !Set(choices.keys).isSubset(of: live) { choices = choices.filter { live.contains($0.key) } }
        if !independent.isEmpty { independent = independent.filter { live.contains($0.key) } }
    }

    func scanned(_ windows: [Instance: [WindowChoice]], sessions found: [Instance: Session] = [:]) {
        guard trusted else { return }
        let current = windows.filter { live.contains($0.key) }
        if choices != current { choices = current }
        reflectSessions(found.filter { live.contains($0.key) })
        group.forgetClosed()
        reflectGroup()
    }

    func reflectSessions(_ found: [Instance: Session]) {
        let previous = sessions
        // 回到登录窗口后可能换成别的账号，之前读到的资料不再可信。
        for owner in found.keys where found[owner] == .login && previous[owner] != .login {
            observed[owner] = nil
            if unread[owner] != nil { unread[owner] = nil }
            unverified.insert(owner)
        }
        if found != previous { sessions = found }
        change { $0.roster.confirm(Set(found.filter { $0.value == .active }.keys)) }
        if found != previous { syncInstances(running) }
    }

    func updateRoster(_ update: (inout Roster) -> Void) {
        change { update(&$0.roster) }
        syncInstances(running)
    }

    func didClose(_ closed: [WindowCloser.Dismissed]) {
        for item in closed {
            let id = item.owner
            group.forget(id)
            independent[id] = item.otherWindows.isEmpty ? nil : item.otherWindows
            if trusted && live.contains(id) { choices[id] = [] }
        }
    }

    // 主窗口关掉后，仍在的独立会话即使成为 AXMain，也只允许用户明确指定接管。
    func preferredWindow(_ owner: Instance, in windows: [WindowChoice]? = nil) -> WindowChoice? {
        let available = windows ?? choices[owner] ?? []
        guard let excluded = independent[owner] else { return available.first }
        return available.first { choice in !excluded.contains { CFEqual($0, choice.element) } }
    }

    func badges(_ labels: [DockLabel], status: [Instance: String] = [:]) {
        let enabled = preferences.showsUnread && trusted
        // 先用全部进程判定角标归属，再过滤登录窗口，避免把多开的合计转给另一账号。
        let result = enabled ? BadgeMap.resolve(labels, live: running, status: status)
            .filter { sessions[$0.key] != .login } : [:]
        if result != unread { unread = result }
    }

    func toggleBadges() {
        change { $0.showDockBadges = !$0.showsUnread }
        badges([])
        refresh()
    }

    func setTrust(_ access: Bool) {
        guard trusted != access else { return }
        trusted = access
        limited = false
        if !access {
            accounts.stop()
            choices = [:]
            observed = [:]
            sessions = [:]
            recheckAll()
            pendingSelection = nil
            badges([])
            watcher.watch(nil)
        } else { watchSelection() }
        layoutChanged(nil)
    }

    func skipWelcome() {
        limited = true
        layoutChanged(nil)
    }

    func showWelcome() {
        limited = false
        layoutChanged(nil)
    }

    func toggleRail() {
        guard !needsWelcome else { return }
        change { $0.compact.toggle() }
        let pair = trusted ? group.follow(in: layout) : nil
        layoutChanged(pair?.rail)
    }

    func change(_ update: (inout Preferences) -> Void) {
        var next = preferences
        update(&next)
        guard next != preferences else { return }
        preferences = next
        group.minimizePrevious = next.minimizePrevious
        do { try storage.write(next) }
        catch { inform("设置未写入，本次更改只在当前会话生效") }
    }

    func edit(_ id: UUID, alias: String, avatar: Data?) {
        change { $0.roster.update(id, alias: alias, avatar: avatar) }
        syncInstances(running)
    }

    func display(_ row: Profile) -> Profile {
        guard let suggestion = observed[row.instance] else { return row }
        var preview = row
        if !row.customized {
            preview.alias = suggestion.name
            preview.signature = suggestion.signature
        }
        if row.avatar == nil && preferences.matchQQProfiles == true { preview.avatar = suggestion.avatar }
        return preview
    }

    func observeAccounts(_ values: [Instance: AccountDetails]) {
        guard trusted else { return }
        // 读取期间账号可能已经退出，迟到的昵称不属于下一个登录的人。
        let available = values.filter {
            live.contains($0.key) && $0.key.app.kind == .qq && sessions[$0.key] != .login
        }
        guard !available.isEmpty else { return }
        let combined = observed.merging(available) { _, new in new }
        guard combined != observed else { return }
        observed = combined
        syncInstances(running)
    }

    func matching(_ row: Profile, details: AccountDetails) -> Profile? {
        var seen = observed
        seen[row.instance] = details
        return preferences.roster.matchCandidate(row, seen: seen, live: live)
    }

    @discardableResult
    func save(_ row: Profile, details: AccountDetails, automatic: Bool? = nil) -> Bool {
        guard let current = profiles.first(where: { $0.id == row.id && $0.instance == row.instance }),
              current.details == row.details, details.name.count <= Roster.nameLimit else { return false }
        let choice = row.instance.app.kind == .qq ? automatic : nil
        if choice != nil { accounts.stop() }
        let previewOnly = choice == true && !row.customized && details.signature == nil && observed[row.instance] == details
        let previous = matching(row, details: details)
        change {
            if let previous, previous.details == details { $0.roster.useSaved(previous.id, for: row.id, live: live) }
            if !previewOnly { $0.roster.save(row.id, details: details, live: live) }
            if let choice { $0.matchQQProfiles = choice }
        }
        if choice == false { observed = observed.mapValues { AccountDetails(name: $0.name) } }
        syncInstances(running)
        return true
    }

    func reorder(_ id: UUID, to target: UUID) {
        change { $0.roster.move(id, to: target) }
        syncInstances(running)
    }

    func recover(_ id: UUID, for target: UUID) {
        change { $0.roster.useSaved(id, for: target, live: live) }
        syncInstances(running)
    }

    func saved(for row: Profile) -> [Profile] {
        preferences.roster.saved(for: row.instance, live: live)
    }

    func inform(_ message: String) {
        messageTask?.cancel()
        notice = message
        messageTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    func clearNotice() {
        messageTask?.cancel()
        if notice != nil { notice = nil }
    }

    func reflectGroup(rebind: Bool = false) {
        if pendingRestore != group.unconfirmed {
            pendingRestore = group.unconfirmed
        }
        let changed = group.active != selected
        if attached != group.members {
            attached = group.members
        }
        if changed { selected = group.active }
        if changed || rebind { watchSelection() }
    }

    func watchSelection() {
        let bound = group.active.flatMap { group.bound($0) as? ManagedWindow }
        watcher.watch(trusted ? bound : nil)
    }
}
