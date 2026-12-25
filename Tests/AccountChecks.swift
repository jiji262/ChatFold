import Foundation
#if !STANDALONE
@testable import ChatFold
#endif

extension Suite {
    private func seen(_ name: String, _ mark: UInt8? = nil) -> AccountDetails {
        AccountDetails(name: name, avatar: mark.map { Data([$0]) }, signature: mark.map { Data([$0, $0]) })
    }

    // 登录过两个 QQ 后全部退出，昵称已经记下，没有填写任何备注。
    private func rememberedPair() -> Roster {
        var roster = Roster()
        let live: Set = [instance("QQ", 301), instance("QQ", 302)]
        _ = roster.synchronize([instance("QQ", 301), instance("QQ", 302)])
        roster.confirm(live)
        roster.identify([instance("QQ", 301): seen("青山"), instance("QQ", 302): seen("飞鸟")], live: live, waiting: [])
        _ = roster.synchronize([])
        return roster
    }

    func offlineAccounts() {
        let chat = instance("WeChat", 310)
        let copy = instance("WeChat2", 311)
        var roster = Roster()
        let first = roster.synchronize([chat, copy])
        roster.confirm([chat])
        expect(roster.synchronize([]).isEmpty, "没有客户端运行时不当作在线")
        expect(roster.accounts(live: []).map(\.id) == [first[0].id], "登录过的微信离线后仍列出，只打开过登录窗口的不列出")
        expect(roster.accounts(live: [copy]).count == 2, "正在运行但还没登录的客户端也占一行")
        _ = roster.synchronize([copy, instance("WeChat", 312)])
        expect(roster.accounts(live: [copy, instance("WeChat", 312)]).map(\.id) == first.map(\.id),
               "重新登录后沿用原来的位置和标识")
        let pair = rememberedPair()
        expect(pair.accounts(live: []).map(\.title) == ["青山", "飞鸟"], "离线 QQ 按上次昵称列出")
        expect(pair.records.allSatisfy { !$0.customized }, "记住昵称不等于填写了个人备注")
        abandonedLogins()
        legacyRecords()
    }

    private func abandonedLogins() {
        var roster = rememberedPair()
        _ = roster.synchronize([instance("QQ", 320)])
        _ = roster.synchronize([])
        expect(roster.accounts(live: []).count == 2, "打开 QQ 但没有登录就关掉，不多出一行")
        var plain = Roster()
        let live: Set = [instance("QQ", 321), instance("QQ", 322)]
        _ = plain.synchronize([instance("QQ", 321), instance("QQ", 322)])
        plain.confirm(live)
        _ = plain.synchronize([])
        expect(plain.accounts(live: []).map(\.title) == ["QQ 1", "QQ 2"], "读不到昵称的 QQ 也保留位置")
        _ = plain.synchronize([instance("QQ", 323)])
        _ = plain.synchronize([])
        expect(plain.records.count == 2, "反复启动不会越积越多")
        unnamedAccounts()
    }

    private func unnamedAccounts() {
        var roster = rememberedPair()
        let hidden = instance("QQ", 324)
        _ = roster.synchronize([hidden])
        roster.confirm([hidden])
        _ = roster.synchronize([])
        expect(roster.accounts(live: []).count == 3, "没读到昵称的账号退出后同样留在列表")
        let kept = roster.records[2].id
        // 下一个登录的是已有账号。先接替了无名的那一行，认出后要让出来，不能把它吞掉。
        let next = instance("QQ", 325, 500)
        _ = roster.synchronize([next])
        roster.confirm([next])
        roster.identify([next: seen("青山")], live: [next], waiting: [])
        expect(roster.synchronize([next]).map(\.title) == ["青山"] && roster.records.map(\.id).contains(kept) &&
               roster.records.count == 3, "没有昵称的账号不会被别的账号登录后吞掉")
        _ = roster.synchronize([])
        let clicked = instance("QQ", 327, 700)
        _ = roster.synchronize([clicked])
        roster.assign(kept, to: clicked)
        roster.match([clicked: seen("飞鸟")], live: [clicked])
        roster.identify([clicked: seen("飞鸟")], live: [clicked], waiting: [])
        expect(roster.synchronize([clicked]).map(\.title) == ["飞鸟"] && roster.records.map(\.id).contains(kept),
               "点无名账号却登录了已有账号时，两行都保留")
        _ = roster.synchronize([])
        let named = instance("QQ", 328, 800)
        _ = roster.synchronize([named])
        roster.identify([named: seen("新朋友")], live: [named], waiting: [])
        expect(roster.synchronize([named]).map(\.id) == [kept] && roster.records.count == 3, "无名账号登录后读到新昵称即补上名字")
        temporaryRows()
        renamedFirst()
    }

    private func temporaryRows() {
        var roster = rememberedPair()
        let process = instance("QQ", 329, 900)
        _ = roster.synchronize([process])
        roster.confirm([process])
        roster.identify([process: seen("青山")], live: [process], waiting: [])
        expect(roster.synchronize([process]).map(\.title) == ["青山"] && roster.records.count == 2,
               "认出是已有账号后并入原来的行，不留下多余的一行")
        var matched = Roster()
        let old = instance("QQ", 330)
        let row = matched.synchronize([old])[0]
        matched.save(row.id, details: seen("同名", 5), live: [old])
        _ = matched.synchronize([])
        let next = instance("QQ", 331, 900)
        _ = matched.synchronize([next])
        matched.confirm([next])
        matched.match([next: seen("同名", 5)], live: [next])
        expect(matched.synchronize([next]).map(\.id) == [row.id] && matched.records.count == 1, "凭头像认出时同样并入原来的行")
    }

    private func renamedFirst() {
        var roster = rememberedPair()
        let process = instance("QQ", 326, 600)
        let row = roster.synchronize([process])[0]
        roster.confirm([process])
        roster.update(row.id, alias: "小号", avatar: nil)
        roster.identify([process: seen("青山")], live: [process], waiting: [])
        expect(roster.accounts(live: [process]).map(\.title) == ["飞鸟", "小号"], "认出之前就改了备注，也不残留重复的未登录账号")
    }

    // 旧版设置没有昵称和登录标记，缺少这两项时必须照常读取。
    private func legacyRecords() {
        var roster = Roster()
        let row = roster.synchronize([instance("WeChat", 330)])[0]
        roster.update(row.id, alias: "工作", avatar: nil)
        guard let data = try? JSONEncoder().encode(roster), let text = String(data: data, encoding: .utf8),
              !text.contains("nickname"), !text.contains("standing"),
              let old = try? JSONDecoder().decode(Roster.self, from: data) else {
            return expect(false, "读取旧版账号列表")
        }
        expect(old.accounts(live: []).map(\.title) == ["工作"], "旧版保存过备注的账号直接列出")
    }

    func accountLogins() {
        var roster = rememberedPair()
        let ids = roster.records.map(\.id)
        let process = instance("QQ", 340, 500)
        _ = roster.synchronize([process])
        roster.assign(ids[1], to: process)
        expect(roster.synchronize([process]).map(\.id) == [ids[1]], "点击离线账号登录后，新进程归到这个账号")
        expect(roster.records.map(\.id) == ids, "扫描时临时出现的记录随之清理")
        roster.verify([process: seen("飞鸟")], live: [process])
        expect(roster.synchronize([process]).map(\.id) == [ids[1]], "登录的正是所点账号时保持不变")
        roster.verify([process: seen("青山")], live: [process])
        _ = roster.synchronize([process])
        roster.identify([process: seen("青山")], live: [process], waiting: [])
        expect(roster.synchronize([process]).map(\.id) == [ids[0]] && roster.records.map(\.id) == ids,
               "在登录窗口里换了账号时，改归到实际登录的账号")
        roster.verify([process: seen("新朋友")], live: [process])
        _ = roster.synchronize([process])
        roster.identify([process: seen("新朋友")], live: [process], waiting: [])
        expect(roster.accounts(live: [process]).map(\.title) == ["青山", "飞鸟", "新朋友"], "登录新账号时另起一行，不冒用旧账号")
        expect(roster.synchronize([process]).map(\.title) == ["新朋友"], "原账号回到未登录")
    }

    func legacyLogins() {
        let first = instance("QQ", 350)
        let second = instance("QQ", 351)
        var roster = Roster()
        let rows = roster.synchronize([first, second])
        roster.save(rows[0].id, details: seen("工作", 7), live: [first, second])
        roster.save(rows[1].id, details: seen("飞鸟", 8), live: [first, second])
        _ = roster.synchronize([])
        let process = instance("QQ", 352, 500)
        _ = roster.synchronize([process])
        roster.assign(rows[0].id, to: process)
        roster.verify([process: seen("飞鸟")], live: [process])
        _ = roster.synchronize([process])
        roster.identify([process: seen("飞鸟")], live: [process], waiting: [])
        expect(roster.synchronize([process]).map(\.id) == [rows[1].id], "旧存档没有昵称时，也能认出登录的是另一个已存账号")
        roster.assign(rows[0].id, to: process)
        roster.verify([process: seen("真实昵称")], live: [process])
        roster.identify([process: seen("真实昵称")], live: [process], waiting: [])
        let current = roster.synchronize([process])
        expect(current.map(\.title) == ["工作"] && current[0].nickname == "真实昵称", "旧备注与昵称不同时保留备注并补记昵称")
    }

    func nicknameMatching() {
        let a = instance("QQ", 360, 600)
        let b = instance("QQ", 361, 600)
        let live: Set = [a, b]
        var roster = rememberedPair()
        let ids = roster.records.map(\.id)
        _ = roster.synchronize([a, b])
        roster.identify([a: seen("飞鸟")], live: live, waiting: [])
        expect(roster.accounts(live: live).count == 4, "另一个进程还没识别时先等待")
        roster.identify([a: seen("飞鸟")], live: live, waiting: [b])
        expect(roster.synchronize([a, b]).first?.id == ids[1], "停在登录窗口的进程没有账号，不妨碍识别")
        roster.identify([a: seen("飞鸟"), b: seen("青山")], live: live, waiting: [])
        expect(roster.synchronize([a, b]).map(\.id) == ids && roster.records.count == 2, "手动打开的 QQ 按昵称归位，不重复列出")
        sameNicknames()
        renamedAccount()
    }

    private func sameNicknames() {
        let a = instance("QQ", 370)
        let b = instance("QQ", 371)
        var roster = Roster()
        let rows = roster.synchronize([a, b])
        roster.save(rows[0].id, details: seen("同名", 1), live: [a, b])
        roster.save(rows[1].id, details: seen("同名", 2), live: [a, b])
        _ = roster.synchronize([])
        let next = instance("QQ", 372, 700)
        _ = roster.synchronize([next])
        roster.identify([next: seen("同名")], live: [next], waiting: [])
        expect(roster.synchronize([next]).first?.identified == false, "两个已存账号同名时不猜")
        roster.match([next: seen("同名", 2)], live: [next])
        expect(roster.synchronize([next]).first?.signature == Data([2, 2]), "同名账号仍可凭头像区分")
    }

    private func renamedAccount() {
        let owner = instance("QQ", 380)
        let other = instance("QQ", 381)
        var roster = Roster()
        let rows = roster.synchronize([owner, other])
        roster.identify([owner: seen("同名"), other: seen("同名")], live: [owner, other], waiting: [])
        _ = roster.synchronize([other])
        roster.identify([other: seen("同名")], live: [other], waiting: [])
        expect(roster.synchronize([other]).map(\.id) == [rows[1].id], "同名账号退出一个，不会占用另一个的位置")
        roster.identify([other: seen("新名字")], live: [other], waiting: [])
        expect(roster.synchronize([other]).map(\.title) == ["新名字"], "登录期间改昵称只更新名称")
    }

    func accountRemoval() {
        let chat = instance("WeChat", 390)
        var roster = Roster()
        let row = roster.synchronize([chat])[0]
        roster.confirm([chat])
        roster.update(row.id, alias: "工作", avatar: Data([1]))
        roster.remove(row.id)
        expect(roster.synchronize([]).isEmpty && roster.accounts(live: []).isEmpty, "删除后不再列出")
        let added = roster.synchronize([instance("WeChat", 391)])
        expect(added.count == 1 && added[0].id != row.id && !added[0].customized, "再次添加时是全新的一行，不恢复旧备注")
        var pair = rememberedPair()
        pair.remove(pair.records[0].id)
        expect(pair.accounts(live: []).map(\.title) == ["飞鸟"], "只删除选中的账号")
    }
}
