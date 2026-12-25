import Foundation

struct AccountDetails: Equatable, Sendable {
    var name: String
    var avatar: Data?
    var signature: Data?
}

enum Standing: String, Codable {
    case online   // 登录过，第一次登录还没有退出
    case listed   // 登录后退出过，已是列表里固定的一行
}

struct Profile: Codable, Equatable, Identifiable {
    let id: UUID
    var instance: Instance
    var number: Int
    var alias = ""
    var avatar: Data?
    var signature: Data?
    var ambiguous = false
    // 上次读到的 QQ 本人昵称，供离线显示和核对账号，不算用户填写的备注。
    var nickname: String?
    // 没有登录过时为 nil，客户端关闭后不再列出。
    var standing: Standing?

    var title: String { alias.isEmpty ? nickname ?? "\(instance.app.kind.name) \(number)" : alias }
    var customized: Bool { !alias.isEmpty || avatar != nil }
    var identified: Bool { customized || nickname != nil }
    // 旧存档没有单独记昵称，备注通常就是当时识别出的昵称。
    var knownName: String? { nickname ?? (alias.isEmpty ? nil : alias) }
    var details: AccountDetails { AccountDetails(name: alias, avatar: avatar, signature: signature) }
}

struct Roster: Equatable, Codable {
    private(set) var records: [Profile] = []
    private(set) var sharedApps: Set<ClientApp>?

    mutating func synchronize(_ running: [Instance]) -> [Profile] {
        let live = Set(running)
        let groups = Dictionary(grouping: live, by: \.app)
        let previous = sharedApps ?? Set(records.filter(\.ambiguous).map(\.instance.app))
        // QQ 即使之前只开过一个账号，下次先启动的也可能是另一个账号。
        let protected = records.filter { $0.instance.app.kind == .qq && $0.identified }.map(\.instance.app)
        let multiple = previous.union(groups.filter { $0.value.count > 1 }.keys).union(protected)
        if !multiple.isEmpty { sharedApps = multiple }
        // 同路径多开时不凭启动顺序猜账号。保留旧备注供本人手动认领。
        for index in records.indices where multiple.contains(records[index].instance.app) {
            records[index].ambiguous = true
        }
        for index in records.indices where records[index].standing == .online && !live.contains(records[index].instance) {
            records[index].standing = .listed
        }
        // 登录过的账号即使没读到昵称也保留，只清理打开后没有登录的进程。
        records.removeAll {
            $0.ambiguous && !live.contains($0.instance) && !$0.identified && $0.standing == nil
        }
        for item in running where !records.contains(where: { $0.instance == item }) {
            add(item, live: live, multiple: multiple.contains(item.app))
        }
        return records.filter { live.contains($0.instance) }
    }

    private mutating func add(_ instance: Instance, live: Set<Instance>, multiple: Bool) {
        // 多开时只有毫无资料的旧记录能由新进程接替，它们彼此没有区别。
        if let index = records.firstIndex(where: {
            $0.instance.app == instance.app && !live.contains($0.instance) &&
                (multiple ? !$0.identified : !$0.ambiguous)
        }) {
            records[index].instance = instance
            return
        }
        let used = Set(records.filter {
            $0.instance.app.kind == instance.app.kind && (!$0.ambiguous || live.contains($0.instance))
        }.map(\.number))
        var number = 1
        while used.contains(number) { number += 1 }
        let row = Profile(id: UUID(), instance: instance, number: number, ambiguous: multiple)
        records.append(row)
    }
}

extension Roster {
    static let nameLimit = 24

    mutating func update(_ id: UUID, alias: String, avatar: Data?) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        let clean = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count <= Self.nameLimit else { return }
        records[index].alias = clean
        records[index].avatar = avatar
        if !records[index].customized { records[index].signature = nil }
    }

    mutating func save(_ id: UUID, details: AccountDetails, live: Set<Instance>) {
        guard let index = records.firstIndex(where: { $0.id == id }),
              live.contains(records[index].instance),
              details.name.trimmingCharacters(in: .whitespacesAndNewlines).count <= Self.nameLimit else { return }
        update(id, alias: details.name, avatar: details.avatar)
        guard records[index].customized else { return }
        records[index].signature = details.signature
    }

    // 头像可来自高分辨率截图。启用自动匹配后，用此进程的 QQ 顶栏作为下次比对的来源。
    mutating func link(_ seen: [Instance: AccountDetails], live: Set<Instance>) {
        for index in records.indices where records[index].customized {
            let owner = records[index].instance
            guard owner.app.kind == .qq, live.contains(owner), let key = seen[owner]?.signature else { continue }
            records[index].signature = key
        }
    }

    mutating func match(_ seen: [Instance: AccountDetails], live: Set<Instance>) {
        let unknown = records.filter { live.contains($0.instance) && !$0.customized }
        for row in unknown {
            guard let old = matchCandidate(row, seen: seen, live: live) else { continue }
            claim(old, for: row)
        }
    }

    // 只有一个离线候选，且其余在线实例均已排除，才允许自动认领。
    func matchCandidate(_ row: Profile, seen: [Instance: AccountDetails], live: Set<Instance>) -> Profile? {
        guard let key = seen[row.instance]?.signature, !key.isEmpty else { return nil }
        let others = records.filter { $0.id != row.id && $0.instance.app == row.instance.app }
        for other in others where live.contains(other.instance) {
            let observed = seen[other.instance]?.signature
            if observed == key || other.signature == key || (!other.customized && observed == nil) { return nil }
        }
        let matches = others.filter { !live.contains($0.instance) && $0.signature == key }
        return matches.count == 1 ? matches.first : nil
    }

    mutating func move(_ id: UUID, to target: UUID) {
        guard id != target, let source = records.firstIndex(where: { $0.id == id }),
              let destination = records.firstIndex(where: { $0.id == target }) else { return }
        let row = records.remove(at: source)
        records.insert(row, at: destination)
    }

    mutating func useSaved(_ id: UUID, for target: UUID, live: Set<Instance>) {
        guard let row = records.first(where: { $0.id == target }),
              live.contains(row.instance), !row.customized,
              let old = saved(for: row.instance, live: live).first(where: { $0.id == id }) else { return }
        update(target, alias: old.alias, avatar: old.avatar)
        if let index = records.firstIndex(where: { $0.id == target }) {
            records[index].signature = old.signature
            records[index].nickname = records[index].nickname ?? old.nickname
            records[index].standing = records[index].standing ?? old.standing
        }
        move(target, to: id)
        records.removeAll { $0.id == id }
    }

    func saved(for instance: Instance, live: Set<Instance>) -> [Profile] {
        records.filter {
            $0.identified && $0.instance.app == instance.app && !live.contains($0.instance)
        }
    }
}

// 侧栏按账号列出，进程只是账号当前的登录位置。
extension Roster {
    func accounts(live: Set<Instance>) -> [Profile] {
        records.filter { live.contains($0.instance) || $0.identified || $0.standing != nil }
    }

    mutating func confirm(_ active: Set<Instance>) {
        for index in records.indices where active.contains(records[index].instance) && records[index].standing == nil {
            records[index].standing = .online
        }
    }

    mutating func remove(_ id: UUID) {
        records.removeAll { $0.id == id }
    }

    // 进程归到指定账号。扫描时为它临时建的记录随下次同步清理。
    mutating func assign(_ id: UUID, to instance: Instance) {
        guard records.contains(where: { $0.id == id && $0.instance.app == instance.app }) else { return }
        for index in records.indices {
            if records[index].id == id { records[index].instance = instance }
            else if records[index].instance == instance { records[index].instance = instance.vacated }
        }
    }

    // 进程认出是已有账号。为它临时建的行不再需要，列表里固定的无名账号只让出进程。
    private mutating func claim(_ saved: Profile, for row: Profile) {
        assign(saved.id, to: row.instance)
        records.removeAll { $0.id == row.id && ($0.identified || $0.standing != .listed) }
    }

    // 登录窗口里可能换了账号。昵称对不上，或明显是另一份存档时，让出进程重新识别。
    mutating func verify(_ seen: [Instance: AccountDetails], live: Set<Instance>) {
        for index in records.indices where records[index].identified {
            let row = records[index]
            guard let details = seen[row.instance] else { continue }
            let mismatch = row.nickname.map { $0 != details.name } ?? records.contains {
                $0.id != row.id && $0.instance.app == row.instance.app && !live.contains($0.instance) &&
                    ($0.knownName == details.name || ($0.signature != nil && $0.signature == details.signature))
            }
            if mismatch { records[index].instance = row.instance.vacated }
        }
    }

    // 头像认不出时用昵称核对。重名，或还有在线账号没认出来时不猜，留给本人认领。
    mutating func identify(_ seen: [Instance: AccountDetails], live: Set<Instance>, waiting: Set<Instance>) {
        for row in records where live.contains(row.instance) && row.instance.app.kind == .qq {
            guard let name = seen[row.instance]?.name, !name.isEmpty else { continue }
            let twins = records.filter {
                $0.instance.app == row.instance.app && !live.contains($0.instance) && $0.knownName == name
            }
            var target = row.id
            let plain = !twins.contains(where: \.customized)
            if row.nickname == nil, let twin = twins.first, plain || !row.customized {
                guard twins.count == 1 || plain,
                      othersDiffer(from: name, row, seen: seen, live: live.subtracting(waiting)) else { continue }
                // 已经填了备注就留下这一行，否则回到原来的位置。
                if row.customized { records.removeAll { $0.id == twin.id } }
                else {
                    target = twin.id
                    claim(twin, for: row)
                }
            }
            if let index = records.firstIndex(where: { $0.id == target }) { records[index].nickname = name }
        }
    }

    private func othersDiffer(from name: String, _ row: Profile, seen: [Instance: AccountDetails],
                              live: Set<Instance>) -> Bool {
        records.allSatisfy { other in
            guard other.id != row.id, other.instance.app == row.instance.app,
                  live.contains(other.instance) else { return true }
            guard let current = seen[other.instance]?.name ?? other.knownName else { return false }
            return current != name
        }
    }
}
