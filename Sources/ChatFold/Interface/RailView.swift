import SwiftUI

struct RailView: View {
    @ObservedObject var desk: Desk
    @Environment(\.colorScheme) private var scheme
    @ViewState private var noticeDetail: String?
    private var color: Palette { Palette(scheme: scheme) }

    var body: some View {
        let outline = RoundedRectangle(cornerRadius: desk.compact ? 20 : 18, style: .continuous)
        ZStack {
            color.base
            if desk.needsWelcome { WelcomeView(desk: desk) }
            else { sidebar }
        }
        .foregroundStyle(color.ink)
        .clipShape(outline)
        .overlay(outline.strokeBorder(color.rule))
        .tint(color.accent)
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            header
            if !desk.trusted { permission }
            if desk.rows.isEmpty { empty }
            else {
                if !desk.compact { section }
                accounts
            }
            if let text = desk.accountActivity ?? desk.notice ?? noticeDetail { message(text) }
            footer
        }
    }

    @ViewBuilder private var header: some View {
        if desk.compact {
            VStack(spacing: 3) {
                Capsule().fill(color.dim.opacity(0.44)).frame(width: 23, height: 4)
                    .frame(width: 52, height: 18).overlay(DragGrip())
                HStack(spacing: 2) {
                    IconAction("sidebar.left", "展开侧栏", run: desk.toggleRail)
                    IconAction("xmark", "关闭窗口和已贴合的聊天窗口") { desk.action(.close) }
                }
            }
            .padding(.top, 5).padding(.bottom, 6)
        } else {
            HStack(spacing: 3) {
                HStack { Wordmark(); Spacer() }.overlay(DragGrip())
                IconAction("sidebar.left", "收起侧栏", run: desk.toggleRail)
                IconAction("xmark", "关闭窗口和已贴合的聊天窗口") { desk.action(.close) }
            }
            .foregroundStyle(color.ink)
            .padding(.horizontal, 13).padding(.top, 13).padding(.bottom, 11)
        }
    }

    private var section: some View {
        HStack(spacing: 5) {
            Text("\(desk.rows.count) 个账号").font(.system(size: 12, weight: .medium))
            Spacer(minLength: 0)
            unreadAction
            refreshButton
        }
        .foregroundStyle(color.dim)
        .padding(.leading, 19).padding(.trailing, 13).padding(.bottom, 3)
    }

    private var refreshButton: some View {
        IconAction("arrow.clockwise", "刷新窗口") {
            desk.refresh()
            desk.inform("已重新查找窗口")
        }
        .foregroundStyle(color.dim)
    }

    @ViewBuilder private var unreadAction: some View {
        if let total = Unread.total(desk.unread.values), let next = desk.nextUnread,
           let row = desk.profiles.first(where: { $0.instance == next }) {
            let name = desk.display(row).title
            Button(action: desk.openUnread) {
                HStack(spacing: 4) {
                    if desk.compact { Image(systemName: "envelope.fill").font(.system(size: 11)) }
                    else { Text("未读") }
                    Text(total).monospacedDigit()
                    if !desk.compact {
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color.unread)
                .padding(.horizontal, desk.compact ? 5 : 9)
                .frame(minHeight: 24)
                .background(color.unread.opacity(0.09), in: Capsule())
                .frame(minHeight: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("未读 \(total)，切换到\(name)")
            .help("切换到「\(name)」（\(next.app.kind.name)），连续点按可轮换未读账号")
        }
    }

    private var accounts: some View {
        ScrollViewReader { reader in
            ScrollView(.vertical) {
                VStack(spacing: 4) {
                    ForEach(desk.rows) { row in
                        AccountRow(desk: desk, profile: desk.display(row)).id(row.id)
                    }
                }
                .padding(.horizontal, desk.compact ? 7 : 8)
                .padding(.bottom, 10)
            }
            .onChange(of: desk.selected) { _, selected in
                if let row = desk.rows.first(where: { $0.instance == selected }) { reader.scrollTo(row.id) }
            }
        }
    }

    @ViewBuilder private var empty: some View {
        if desk.compact {
            Image(systemName: "bubble.left.and.bubble.right").font(.title2).foregroundStyle(color.dim)
                .frame(maxHeight: .infinity)
                .accessibilityLabel("还没有账号，请点下方的添加账号")
        } else {
            VStack(spacing: 9) {
                ViewThatFits(in: .vertical) {
                    VStack(spacing: 9) {
                        Text("添加第一个账号").font(.system(size: 17, weight: .semibold))
                        Text("已打开的微信和 QQ\n会自动出现在这里。")
                            .font(.system(size: 13)).multilineTextAlignment(.center)
                            .lineSpacing(3).foregroundStyle(color.dim)
                    }
                    .padding(.bottom, 12)
                    Text("添加账号").font(.headline)
                    Color.clear.frame(height: 0)
                }
                addButton(.wechat)
                addButton(.qq)
            }
            .padding(.horizontal, 19)
            .frame(maxHeight: .infinity)
        }
    }

    private func addButton(_ kind: ClientKind) -> some View {
        let title = kind == .wechat ? "添加微信账号" : "添加 QQ 账号"
        let identifier = kind == .wechat ? "com.tencent.xinWeChat" : "com.tencent.qq"
        return Button { desk.action(.add(kind)) } label: {
            HStack(spacing: 9) {
                if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                        .resizable().frame(width: 28, height: 28)
                } else {
                    Image(systemName: "person.badge.plus").frame(width: 28)
                }
                Text(title).font(.system(size: 13, weight: .medium))
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(color.dim)
            }
            .padding(.horizontal, 12).frame(height: 44)
            .background(color.control, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(color.rule))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .disabled(desk.accountActivity != nil)
    }

    private var permission: some View {
        Button(action: desk.showWelcome) {
            HStack {
                Image(systemName: "lock.open")
                if !desk.compact { Text("授权后可贴合窗口"); Spacer(); Image(systemName: "chevron.right") }
            }
            .font(.system(size: 12, weight: .medium))
            .padding(10).foregroundStyle(color.accent)
            .background(color.marked, in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12).padding(.bottom, 8)
        .accessibilityLabel("授权后可贴合窗口")
        .help("前往辅助功能授权")
    }

    @ViewBuilder private func message(_ text: String) -> some View {
        if desk.compact {
            let presented = Binding(get: { noticeDetail != nil }, set: { if !$0 { noticeDetail = nil } })
            IconAction(desk.accountActivity == nil ? "info.circle" : "hourglass", text) {
                noticeDetail = text
            }
            .foregroundStyle(color.accent)
            .accessibilityHint("查看完整提示")
            .popover(isPresented: presented, arrowEdge: .trailing) {
                Text(text).frame(width: 190, alignment: .leading).padding(13)
            }
            // 普通提示可留到读完，操作进度则必须随任务结束而消失。
            .onChange(of: desk.accountActivity) { _, activity in
                if noticeDetail != nil { noticeDetail = activity ?? desk.notice }
            }
            .onChange(of: desk.notice) { _, notice in
                if let notice, noticeDetail != nil { noticeDetail = notice }
            }
            .onDisappear { noticeDetail = nil }
            .padding(.vertical, 4)
        } else {
            HStack(spacing: 6) {
                if desk.accountActivity != nil { ProgressView().controlSize(.small) }
                Text(text).font(.system(size: 12, weight: .medium))
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    .help(text)
            }
            .foregroundStyle(color.accent).padding(9)
        }
    }

    @ViewBuilder private var footer: some View {
        Rectangle().fill(color.rule).frame(height: 1).padding(.horizontal, 14)
        if desk.compact {
            VStack(spacing: 6) {
                unreadAction
                IconAction("plus", "添加账号") { desk.action(.launch) }
                IconAction("gearshape", "设置") { desk.action(.settings) }
            }
            .padding(.vertical, 10)
        } else {
            HStack {
                let empty = desk.rows.isEmpty
                Button { desk.action(.launch) } label: {
                    Label(empty ? "更多添加方式" : "添加账号", systemImage: empty ? "ellipsis.circle" : "plus")
                        .font(.system(size: 13, weight: .medium))
                        .padding(.vertical, 7)
                }
                .buttonStyle(.plain).foregroundStyle(color.accent)
                Spacer()
                if empty { refreshButton }
                IconAction("gearshape", "设置") { desk.action(.settings) }
                    .foregroundStyle(color.dim)
            }
            .padding(.leading, 18).padding(.trailing, 13).padding(.vertical, 10)
        }
    }
}
