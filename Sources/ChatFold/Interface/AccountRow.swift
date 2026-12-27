import SwiftUI
import UniformTypeIdentifiers

struct AccountRow: View {
    @ObservedObject var desk: Desk
    let profile: Profile
    @Environment(\.colorScheme) private var scheme
    private var color: Palette { Palette(scheme: scheme) }
    private var compact: Bool { desk.compact }
    private var selected: Bool { desk.selected == profile.instance }
    private var switching: Bool { desk.requested == profile.instance }
    @ViewState private var hovering = false
    private var status: AccountStatus { desk.status(of: profile) }
    private var online: Bool { [.active, .checking, .running].contains(status) }
    private var subtitle: String {
        switch status {
        case .active: return switching ? "正在切换…" : ["已登录", detail].compactMap { $0 }.joined(separator: " · ")
        case .login: return "未登录 · 等待登录"
        case .offline: return "未登录"
        case .starting: return "正在启动…"
        case .checking: return "正在查找窗口"
        case .unidentified: return "可能已登录 · 待识别"
        case .running: return "运行中 · 仅切换应用"
        }
    }

    private var detail: String? {
        let client = profile.instance
        if desk.needsCheck(profile) { return "待核对" }
        if desk.pendingRestore.contains(client) { return "待确认还原" }
        if selected { return "正在使用" }
        if desk.attached.contains(client) { return "已贴合" }
        guard let windows = desk.choices[client] else { return nil }
        guard let target = desk.preferredWindow(client) else {
            return windows.isEmpty ? "点按打开主窗口" : "仅有独立窗口"
        }
        if target.fullscreen { return "全屏中" }
        if target.minimized { return "已最小化" }
        return target.canDock ? nil : "仅切换应用"
    }

    private var hint: String {
        let app = "\(profile.title) · \(profile.instance.app.displayName)"
        switch status {
        case .offline: return "\(app) · 未登录，点按登录"
        case .unidentified: return "\(app) · 有一个\(profile.instance.app.kind.name)还没认出是哪个账号，点按核对"
        default: return "\(app) · \(subtitle) · PID \(profile.instance.pid)"
        }
    }

    private var actionHint: String {
        let app = profile.instance.app.kind.name
        switch status {
        case .offline, .login: return "在\(app)中登录"
        case .unidentified: return "核对已打开的\(app)账号，或重新登录"
        case .running, .starting: return "切换到\(app)应用"
        case .active, .checking: return "打开这个\(app)账号的窗口"
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            selectButton
            if !compact {
                IconAction("ellipsis", "管理 \(profile.title)") { desk.action(.options(profile.id)) }
                    .foregroundStyle(color.dim).padding(.trailing, 5)
            }
        }
        .frame(maxWidth: .infinity, minHeight: compact ? 54 : 58)
        .background(selected ? color.marked : (hovering ? color.hovering : .clear),
                    in: RoundedRectangle(cornerRadius: 13))
        .overlay {
            if switching || (selected && compact) {
                RoundedRectangle(cornerRadius: 13)
                    .strokeBorder(color.accent.opacity(switching ? 1 : 0.55), lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
        .onHover { hovering = $0 }
        .onDrag { NSItemProvider(object: profile.id.uuidString as NSString) }
        .onDrop(of: [.plainText], isTargeted: nil, perform: reorder)
        .contextMenu { actions }
        .help(hint)
    }

    private var selectButton: some View {
        Button { desk.open(profile) } label: {
            HStack(spacing: 9) {
                avatar
                if !compact { identity }
            }
            .padding(.leading, compact ? 0 : 9)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(AccountButtonStyle())
        .accessibilityLabel("\(profile.title)，\(subtitle)")
        .accessibilityValue(desk.unread[profile.instance].map { "未读 \($0.text)" } ?? "")
        .accessibilityHint(actionHint)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(profile.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(online ? color.ink : color.dim)
                    .lineLimit(1).truncationMode(.middle)
                unreadBadge
            }
            Text(status == .login ? "等待登录" : subtitle)
                .font(.system(size: 12))
                .foregroundStyle(selected ? color.accent : color.dim)
                .lineLimit(1).minimumScaleFactor(0.9)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var actions: some View {
        let running = desk.live.contains(profile.instance)
        Button(online ? "切换到\(profile.title)" : "登录\(profile.title)") { desk.open(profile) }
        if running { Button("头像与昵称…") { desk.action(.edit(profile.id)) } }
        if let first = desk.rows.first, first.id != profile.id {
            Button("移到首位") { desk.reorder(profile.id, to: first.id) }
        }
        if running { Button("窗口与标识…") { desk.action(.options(profile.id)) } }
        if desk.attached.contains(profile.instance) {
            Divider()
            Button("解除贴合并还原") { desk.detach(profile.instance) }
        }
        Divider()
        if online { Button("退出登录") { desk.action(.logout(profile.id)) } }
        Button("从列表删除…") { desk.action(.delete(profile.id)) }
    }

    private var avatar: some View {
        let appIcon = NSWorkspace.shared.icon(forFile: profile.instance.app.url.path)
        return AccountAvatar(profile: profile, muted: !online)
            .padding(3)
            .overlay(alignment: .bottomTrailing) {
                Image(nsImage: appIcon).resizable().interpolation(.high)
                    .frame(width: 17, height: 17)
                    .saturation(online ? 1 : 0)
                    .background(selected ? color.marked : color.base, in: Circle())
            }
            .overlay(alignment: .topTrailing) {
                if compact {
                    unreadBadge.overlay(Capsule().stroke(selected ? color.marked : color.base, lineWidth: 1.5))
                        .offset(x: 4, y: -4)
                }
            }
    }

    @ViewBuilder private var unreadBadge: some View {
        if let label = desk.unread[profile.instance] {
            Text(label.text)
                .font(.system(size: compact ? 10 : 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white).padding(.horizontal, compact ? 4 : 5)
                .frame(minWidth: compact ? 16 : 18, minHeight: compact ? 16 : 18)
                .background(color.badge, in: Capsule())
                .fixedSize()
        }
    }

    private func reorder(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first, provider.canLoadObject(ofClass: NSString.self) else { return false }
        let target = profile.id
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let text = object as? String, let id = UUID(uuidString: text) else { return }
            DispatchQueue.main.async { desk.reorder(id, to: target) }
        }
        return true
    }
}

private struct AccountButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.60 : 1)
    }
}
