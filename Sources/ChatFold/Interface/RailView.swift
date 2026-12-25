import SwiftUI

struct RailView: View {
    @ObservedObject var desk: Desk
    @Environment(\.colorScheme) private var scheme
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
            if !desk.compact { section }
            if desk.rows.isEmpty { empty }
            else { accounts }
            if let text = desk.accountActivity ?? desk.notice { message(text) }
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
            Text("账号").font(.system(size: 12, weight: .medium))
            Text("\(desk.rows.count)").font(.system(size: 12, weight: .semibold, design: .rounded))
            Spacer()
            IconAction("arrow.clockwise", "刷新窗口") {
                desk.refresh()
                desk.inform("已重新查找窗口")
            }
        }
        .foregroundStyle(color.dim)
        .padding(.leading, 19).padding(.trailing, 13).padding(.bottom, 3)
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

    private var empty: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "bubble.left.and.bubble.right")
                .font(.system(size: desk.compact ? 22 : 32, weight: .light))
                .foregroundStyle(color.accent)
            if !desk.compact {
                Text("还没有账号").font(.system(size: 15, weight: .semibold))
                Text("点击下方「添加账号」登录，\n或打开已有的微信和 QQ。")
                    .font(.system(size: 12)).multilineTextAlignment(.center)
                    .lineSpacing(3).foregroundStyle(color.dim)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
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
        .help("前往辅助功能授权")
    }

    private func message(_ text: String) -> some View {
        Group {
            if desk.compact {
                Image(systemName: "info.circle").help(text)
            } else {
                Text(text).font(.system(size: 12, weight: .medium)).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(color.accent).padding(9)
    }

    @ViewBuilder private var footer: some View {
        Rectangle().fill(color.rule).frame(height: 1).padding(.horizontal, 14)
        if desk.compact {
            VStack(spacing: 6) {
                IconAction("plus", "添加账号") { desk.action(.launch) }
                IconAction("gearshape", "设置") { desk.action(.settings) }
            }
            .padding(.vertical, 10)
        } else {
            HStack {
                Button { desk.action(.launch) } label: {
                    Label("添加账号", systemImage: "plus")
                        .font(.system(size: 13, weight: .medium))
                        .padding(.vertical, 7)
                }
                .buttonStyle(.plain).foregroundStyle(color.accent)
                Spacer()
                IconAction("gearshape", "设置") { desk.action(.settings) }
                    .foregroundStyle(color.dim)
            }
            .padding(.leading, 18).padding(.trailing, 13).padding(.vertical, 10)
        }
    }
}
