import Foundation
#if !STANDALONE
@testable import ChatFold
#endif

extension Suite {
    func instance(_ appName: String, _ pid: Int32, _ born: TimeInterval = 100) -> Instance {
        let url = URL(fileURLWithPath: "/Applications/\(appName).app")
        let app = ClientApp(kind: appName == "QQ" ? .qq : .wechat, url: url)
        return Instance(app: app, pid: pid, born: born)
    }

    func discovery() {
        let one = instance("WeChat", 3)
        let two = instance("WeChat2", 6)
        let qq = instance("QQ", 9)
        let other = instance("QQ", 12)
        var roster = Roster()
        let original = roster.synchronize([one, qq, two, other, one])
        expect(original.map(\.title) == ["微信 1", "QQ 1", "微信 2", "QQ 2"], "发现多副本、同路径多实例且排除重复")
        let refreshed = roster.synchronize([other, two, qq, one])
        expect(original == refreshed, "扫描次序变化不改变侧栏次序")
        expect(refreshed.filter(\.ambiguous).map(\.instance) == [qq, other], "同路径多开仅可按进程会话关联")
        let next = roster.synchronize([one, two, qq, instance("QQ", 12, 200)])
        guard next.count == 4 else { return expect(false, "重新启动后保留所有运行实例") }
        expect(next[3].id != original.last?.id, "重用 PID 的进程不可沿用多开身份")
        expect(next[3].number == 2, "回收离线实例占用的序号")
        let reopened = roster.synchronize([instance("WeChat", 8), two, qq])
        expect(reopened.first?.id == original.first?.id, "独立微信副本重启沿用标识")
    }
}

extension Suite {
    func matchMultiple() {
        let a = instance("QQ", 51)
        let b = instance("QQ", 52)
        var roster = Roster()
        let first = roster.synchronize([a, b])
        let work = AccountDetails(name: "客户", avatar: Data([1]), signature: Data([1, 1]))
        let home = AccountDetails(name: "家人", avatar: Data([2]), signature: Data([2, 2]))
        roster.save(first[0].id, details: work, live: [a, b])
        roster.save(first[1].id, details: home, live: [a, b])
        guard let data = try? JSONEncoder().encode(roster),
              var restarted = try? JSONDecoder().decode(Roster.self, from: data) else {
            return expect(false, "已确认的资料可跨重启保存")
        }
        let x = instance("QQ", 51, 222)
        let y = instance("QQ", 52, 222)
        _ = restarted.synchronize([x, y])
        let identical = AccountDetails(name: "同名", avatar: nil, signature: nil)
        restarted.match([x: identical, y: identical], live: [x, y])
        expect(restarted.synchronize([x, y]).allSatisfy { !$0.customized }, "只有昵称时不猜测多开的身份")
        restarted.match([x: work], live: [x, y])
        expect(restarted.synchronize([x, y]).allSatisfy { !$0.customized }, "另一个进程未打开时，不能抢先认领")
        restarted.match([x: work, y: work], live: [x, y])
        expect(restarted.synchronize([x, y]).allSatisfy { !$0.customized }, "两份相同的资料不能自动认领")
        restarted.match([x: home, y: work], live: [x, y])
        let rows = restarted.synchronize([x, y])
        expect(rows.map(\.instance) == [y, x], "重启顺序改变仍按已确认的资料恢复排序")
        expect(rows.map(\.alias) == ["客户", "家人"] && rows[0].avatar == work.avatar, "备注和头像一起恢复")
        expect(restarted.records.count == 2, "成功匹配后不留下重复的旧记录")
        restarted.match([x: work, y: home], live: [x, y])
        expect(restarted.synchronize([x, y]) == rows, "不擅自替换当前已经确认的两个账号")
        restarted.update(rows[0].id, alias: "", avatar: nil)
        expect(restarted.records[0].signature == nil, "清空资料时一并清空匹配标记")
        var once = Roster()
        let initial = once.synchronize([a])[0]
        once.save(initial.id, details: work, live: [a])
        _ = once.synchronize([])
        let firstBoot = once.synchronize([b])
        expect(firstBoot[0].alias.isEmpty, "单开过的 QQ 也不能凭应用路径把资料给先启动的另一个账号")
        _ = once.synchronize([b, x])
        once.match([b: home, x: work], live: [b, x])
        expect(once.synchronize([b, x]).first(where: { $0.instance == x })?.alias == "客户", "单开转多开时按匹配结果恢复")
    }

    func rememberMultiple() {
        let first = instance("QQ", 81)
        let second = instance("QQ", 82)
        var roster = Roster()
        let all = roster.synchronize([first, second])
        roster.update(all[0].id, alias: "团队", avatar: nil)
        _ = roster.synchronize([])
        let third = instance("QQ", 83)
        let active = roster.synchronize([third])
        roster.useSaved(all[0].id, for: active[0].id, live: [third])
        let next = roster.synchronize([instance("QQ", 84)])
        expect(next.first?.customized == false, "多开过的应用重新单开后也不能转移他人标识")
        expect(next.first?.ambiguous == true, "多开历史跨空列表保留")
    }

    func editing() {
        let one = instance("QQ", 1)
        let two = instance("QQ", 2)
        let new = instance("QQ", 3)
        var roster = Roster()
        let start = roster.synchronize([one, two])
        guard start.count == 2 else { return expect(false, "两个实例均可编辑") }
        let avatar = Data([7, 5])
        roster.update(start[1].id, alias: "  工作  ", avatar: avatar)
        roster.move(start[1].id, to: start[0].id)
        roster.move(UUID(), to: start[0].id)
        guard let data = try? JSONEncoder().encode(roster),
              var reload = try? JSONDecoder().decode(Roster.self, from: data)
        else { return expect(false, "账号设置可保存加载") }
        let resumed = reload.synchronize([one, two])
        expect(resumed.first?.title == "工作", "保存排序与去空格的备注")
        expect(resumed.first?.avatar == avatar, "自定义头像保持")
        reload.useSaved(start[1].id, for: start[0].id, live: [one, two])
        expect(reload.records == resumed, "不覆盖其他运行中的标识")
        let changed = reload.synchronize([one, new])
        expect(!changed.contains(where: \.customized), "新 QQ 进程不继承旧号备注")
        let saved = reload.saved(for: new, live: [one, new])
        expect(saved.map(\.title) == ["工作"], "可手动选择原 QQ 标识")
        let fresh = changed.first { $0.instance == new }!
        reload.useSaved(start[1].id, for: fresh.id, live: [one, new])
        let final = reload.synchronize([one, new])
        expect(final.first(where: { $0.instance == new })?.title == "工作", "用户指定恢复旧备注")
        expect(reload.saved(for: new, live: [one, new]).isEmpty, "成功恢复后旧标识不再重复")
    }
}
