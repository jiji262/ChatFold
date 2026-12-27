import SwiftUI

struct WelcomeView: View {
    @ObservedObject var desk: Desk
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let color = Palette(scheme: scheme)
        VStack(spacing: 0) {
            HStack {
                Wordmark(english: true)
                Spacer()
                IconAction("xmark", "关闭窗口") { desk.action(.close) }
                    .foregroundStyle(color.dim)
            }
            .overlay(DragGrip().padding(.trailing, 36))
            .padding(.horizontal, 16)
            .padding(.top, 12)
            WindowIllustration()
                .frame(height: 148)
                .accessibilityHidden(true)
                .padding(.top, 4)
            Text("一键切换微信和 QQ")
                .font(.system(size: 22, weight: .bold))
            Text("在「辅助功能」中允许叠语控制窗口。点选账号后，聊天窗口就会贴在侧栏旁。")
                .font(.system(size: 13)).lineSpacing(4)
                .multilineTextAlignment(.center).foregroundStyle(color.dim)
                .frame(width: 274).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 9)
            Label("资料仅在本机处理，不读取聊天内容", systemImage: "lock.shield")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(color.dim)
                .padding(.top, 12)
            Spacer(minLength: 10)
            actions.padding(.horizontal, 25)
        }
        .foregroundStyle(color.ink)
    }

    var actions: some View {
        VStack(spacing: 13) {
            Button {
                desk.action(.permission)
            } label: {
                HStack(spacing: 6) {
                    Text("打开辅助功能设置")
                    Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .semibold))
                }
            }
            .buttonStyle(ActionStyle())
            HStack(spacing: 12) {
                Button("在访达中显示叠语") { desk.action(.showInFinder) }
                    .help("列表里找不到叠语时，可从访达将它拖入辅助功能列表")
                Divider().frame(height: 12)
                Button("暂不授权，仅切换应用") { desk.skipWelcome() }
            }
            .buttonStyle(.plain)
            .font(.system(size: 12))
            .foregroundStyle(Palette(scheme: scheme).accent)
        }
        .padding(.bottom, 23)
    }
}

struct WindowIllustration: View {
    @Environment(\.colorScheme) private var scheme
    private var palette: Palette { Palette(scheme: scheme) }

    var body: some View {
        ZStack {
            RadialGradient(colors: [palette.accent.opacity(0.14), .clear], center: .center,
                           startRadius: 4, endRadius: 80)
            HStack(spacing: 7) {
                VStack(spacing: 7) {
                    ForEach([0x18BF88, 0x2D6CED, 0x89A2D3], id: \.self) { hex in
                        Image(systemName: hex == 0x2D6CED ? "person.fill" : "bubble.left.and.bubble.right.fill")
                            .font(.system(size: 10)).foregroundStyle(.white)
                            .frame(width: 21, height: 21)
                            .background(Color(hex: hex), in: Circle())
                    }
                }
                .frame(width: 38, height: 98)
                .background(palette.dark ? Color(hex: 0x363F53) : .white, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.rule))
                chat
            }
            .shadow(color: Color(hex: 0x103780).opacity(0.15), radius: 10, y: 6)
            Image(systemName: "cursorarrow")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(palette.ink)
                .shadow(color: palette.base, radius: 1.5)
                .offset(x: -53, y: 11)
        }
    }

    private var chat: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                ForEach(0..<3) { _ in Circle().fill(palette.dim.opacity(0.42)).frame(width: 5, height: 5) }
            }
            Capsule().fill(palette.marked).frame(width: 74, height: 14)
            Capsule().fill(Color(hex: 0x3379FA)).frame(width: 58, height: 14)
                .frame(maxWidth: .infinity, alignment: .trailing)
            Capsule().fill(Color(hex: 0x65E2C4)).frame(width: 46, height: 14)
        }
        .padding(.horizontal, 13)
        .frame(width: 139, height: 98)
        .background(palette.dark ? Color(hex: 0x363F53) : .white, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.rule))
    }
}
