import Foundation
#if !STANDALONE
@testable import ChatFold
#endif

extension Suite {
    func unreadBadges() {
        let first = instance("WeChat", 210)
        let second = instance("WeChat2", 211)
        let qq = instance("QQ", 212)
        let alias = instance("QQ", 213)
        let unique = [first, second, qq]
        let samples = [
            DockLabel(url: first.app.url, label: "5"),
            DockLabel(url: second.app.url, label: "99+"),
            DockLabel(url: qq.app.url, label: "2")
        ]
        let counts = BadgeMap.resolve(samples, live: unique)
        expect(counts[first]?.text == "5" && counts[second]?.text == "99+", "保留精确数字和数字下限")
        expect(Unread("00000009")?.text == "9", "角标去掉无意义的前导零")
        expect(Unread("0007+")?.text == "7+" && Unread("123")?.text == "99+", "角标在窄栏中最多三字符")
        expect(BadgeMap.next(unique, counts: counts) == second, "未读多的账号优先")
        let ambiguous = BadgeMap.resolve(samples, live: unique + [alias])
        expect(ambiguous[qq] == nil && ambiguous[alias] == nil, "同路径多开不猜未读归属")
        expect(ambiguous[second] == counts[second], "其他路径的数字仍然有效")
        let duplicate = BadgeMap.resolve(samples + [samples[0]], live: [first])
        expect(duplicate.isEmpty, "存在重复程序坞项目时忽略该应用")
        let status = [qq: "7", alias: "28", first: "0", second: "3"]
        let mixed = BadgeMap.resolve(samples, live: unique + [alias], status: status)
        expect(mixed[qq]?.count == 7 && mixed[alias]?.count == 28, "按进程归属多开未读数")
        expect(mixed[second]?.count == 3 && mixed[first] == nil, "进程数字和清零优先于程序坞")
        expect(Unread.total(mixed.values) == "38", "按账号去重后再求和，不重复累加程序坞数字")
        expect(Unread.total(duplicate.values) == nil, "没有可靠归属时不显示汇总角标")
        for (labels, expected) in [(["93", "6"], "99"), (["94", "6"], "99+"),
                                   (["7+", "3"], "10+"), ([String(Int.max), "5"], "99+")] {
            expect(Unread.total(labels.compactMap(Unread.init)) == expected, "未读合计保留上限和近似值 \(expected)")
        }
        let restarted = instance("QQ", qq.pid, 200)
        expect(BadgeMap.resolve([], live: [restarted], status: status).isEmpty, "不把旧扫描交给复用 PID 的新进程")
        for raw in ["", "0", "未读", "10:12", "3个任务", "1+2", "−5", "🎉", " 0+", "7\n8"] {
            expect(Unread(raw) == nil, "忽略非消息数字标签 \(raw)")
        }
        let tied = [first: Unread("6")!, second: Unread("6")!]
        expect(BadgeMap.next([second, first], counts: tied) == second, "同数按侧栏次序")
    }
}
