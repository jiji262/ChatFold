import Foundation

struct Unread: Equatable {
    private static let limit = 99
    private let lowerBound: Bool
    let count: Int
    var text: String { Self.label(count, lowerBound: lowerBound) }

    init?(_ raw: String) {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        lowerBound = clean.hasSuffix("+")
        let number = lowerBound ? String(clean.dropLast()) : clean
        guard number.utf8.allSatisfy({ (48...57).contains($0) }),
              let count = Int(number), count > 0 else { return nil }
        self.count = count
    }

    static func total(_ badges: some Sequence<Unread>) -> String? {
        var sum = 0
        var approximate = false
        for badge in badges {
            guard badge.count <= limit - sum else { return "\(limit)+" }
            sum += badge.count
            approximate = approximate || badge.lowerBound
        }
        return sum == 0 ? nil : label(sum, lowerBound: approximate)
    }

    private static func label(_ count: Int, lowerBound: Bool) -> String {
        count > limit ? "\(limit)+" : String(count) + (lowerBound ? "+" : "")
    }
}

struct DockLabel {
    let url: URL
    let label: String
}

enum BadgeMap {
    static func resolve(_ samples: [DockLabel], live: [Instance],
                        status: [Instance: String] = [:]) -> [Instance: Unread] {
        let running = Dictionary(grouping: live, by: { $0.app.url.standardizedFileURL.path })
        let labels = Dictionary(grouping: samples, by: { $0.url.standardizedFileURL.path })
        var result: [Instance: Unread] = [:]
        for (path, entries) in labels {
            guard entries.count == 1, let targets = running[path], targets.count == 1,
                  let owner = targets.first else { continue }
            result[owner] = Unread(entries[0].label)
        }
        // 同路径多开也可以用各自的状态项。明确清零时不要沿用滞后的程序坞数字。
        for owner in live {
            guard let text = status[owner] else { continue }
            result[owner] = Unread(text)
        }
        return result
    }

    static func next(_ order: [Instance], counts: [Instance: Unread], after current: Instance? = nil) -> Instance? {
        // 切到窗口并不代表消息已读。按未读数循环，同数保留侧栏顺序。
        let ranked = order.filter { counts[$0] != nil }.sorted {
            (counts[$0]?.count ?? 0) > (counts[$1]?.count ?? 0)
        }
        guard let current, let index = ranked.firstIndex(of: current) else { return ranked.first }
        return ranked[(index + 1) % ranked.count]
    }
}
