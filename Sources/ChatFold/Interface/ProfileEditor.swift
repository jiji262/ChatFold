import AppKit
import SwiftUI

struct ProfileForm: View {
    @ObservedObject var draft: ProfileDraft
    @ViewState private var cropping = false
    @Environment(\.colorScheme) private var scheme
    private var color: Palette { Palette(scheme: scheme) }
    private var tooLong: Bool { draft.clean.count > Roster.nameLimit }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            identity.disabled(draft.working)
            Divider()
            profileActions
            if draft.kind == .qq {
                Toggle("打开 QQ 时自动识别头像并匹配已存资料",
                       isOn: Binding(get: { draft.automatic }, set: draft.setAutomatic))
                    .disabled(draft.working)
            }
            guidance
            HStack {
                if draft.kind == .qq && draft.needsRecording {
                    Button("打开录屏设置") { showPrivacy() }
                }
                Spacer()
                Button("取消") { draft.window?.close() }.keyboardShortcut(.cancelAction)
                Button("保存", action: draft.onSave).keyboardShortcut(.defaultAction)
                    .disabled(tooLong || draft.working)
            }
        }
        .padding(22).frame(width: 422)
        .background(color.base)
        .sheet(isPresented: $cropping) {
            if let card = draft.screenshot { AvatarCrop(card: card, save: draft.useCrop) }
        }
    }

    private var identity: some View {
        var preview = draft.profile
        preview.alias = draft.clean
        preview.avatar = draft.avatar
        return HStack(spacing: 16) {
            AccountAvatar(profile: preview, diameter: 68)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("昵称或备注").font(.headline).foregroundStyle(color.ink)
                    Spacer()
                    Text("\(draft.clean.count) / \(Roster.nameLimit)").font(.caption.monospacedDigit())
                        .foregroundStyle(tooLong ? color.unread : color.dim)
                }
                TextField("留空使用默认名称", text: $draft.name)
                    .accessibilityLabel("昵称或备注")
                    .textFieldStyle(.roundedBorder).controlSize(.large)
                avatarButtons
            }
        }
    }

    private var avatarButtons: some View {
        HStack(spacing: 13) {
            Button("选择头像…") { draft.selectImage(asCard: false) }
            if draft.screenshot != nil { Button("框选头像…") { cropping = true } }
            if draft.avatar != nil {
                Button("移除头像") { draft.avatar = nil; draft.warning = nil; draft.note = nil }
            }
        }
        .buttonStyle(.link)
        .tint(color.accent)
        .font(.callout)
        .frame(height: 18)
    }

    private var profileActions: some View {
        HStack(spacing: 12) {
            if draft.kind == .qq {
                Button { draft.recognize() } label: {
                    Label(draft.openQQ ? "打开 QQ 并识别" : "识别 QQ 资料", systemImage: "person.crop.rectangle")
                }
            }
            Button { draft.selectImage(asCard: true) } label: {
                Label("导入资料截图…", systemImage: "photo")
            }
            if draft.working { ProgressView().controlSize(.small) }
        }
        .controlSize(.large)
        .disabled(draft.working)
    }

    private var hint: String {
        switch draft.kind {
        case .wechat:
            return "可导入微信「账号与存储」页面截图，或带微信号的个人名片截图。图片仅在本机处理。"
        case .qq:
            return "自动匹配适用于所有 QQ 账号。识别头像需要录屏权限，只截取顶栏的本人头像。也可导入带 QQ 号的资料卡截图，在本机处理。"
        }
    }

    private var warning: String? {
        guard tooLong else { return draft.warning }
        return "昵称或备注最多 \(Roster.nameLimit) 个字，请删去 \(draft.clean.count - Roster.nameLimit) 个字。"
    }

    private var guidance: some View {
        let message = draft.working ? "正在本机识别，请稍候…" : warning ?? draft.note ?? hint
        return HStack(alignment: .top, spacing: 6) {
            Image(systemName: warning == nil ? "info.circle" : "exclamationmark.triangle")
                .accessibilityHidden(true)
            Text(message).lineSpacing(3)
        }
        .font(.callout)
        .foregroundStyle(warning == nil ? color.dim : color.unread)
        .frame(maxWidth: .infinity, minHeight: 60, maxHeight: 60, alignment: .topLeading)
    }

    private func showPrivacy() {
        let address = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }
}

@MainActor
final class ProfileEditor: NSObject, NSWindowDelegate {
    private struct EditorID: Hashable {
        let id: UUID
        let instance: Instance
    }
    private var windows: [EditorID: NSPanel] = [:]
    private var activeLevel = NSWindow.Level.normal

    func setPinned(_ pinned: Bool) {
        activeLevel = pinned ? .floating : .normal
        for panel in windows.values {
            panel.level = panel.isKeyWindow ? activeLevel : .normal
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        (notification.object as? NSPanel)?.level = activeLevel
    }

    func windowDidResignKey(_ notification: Notification) {
        (notification.object as? NSPanel)?.level = .normal
    }

    func windowWillClose(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel else { return }
        (panel.contentView as? NSHostingView<ProfileForm>)?.rootView.draft.cancel()
        windows = windows.filter { $0.value !== panel }
    }

    func present(_ row: Profile, desk: Desk) {
        setPinned(desk.preferences.sidebarPinned)
        let key = EditorID(id: row.id, instance: row.instance)
        if let window = windows[key] {
            window.level = activeLevel
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            return
        }
        let draft = ProfileDraft(row, desk: desk)
        let content = NSHostingView(rootView: ProfileForm(draft: draft))
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: content.fittingSize),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        windows[key] = panel
        panel.delegate = self
        let client = "\(row.instance.app.kind.name) \(row.number)"
        let name = desk.display(row).title
        panel.title = name == client ? "头像与昵称 · \(client)" : "头像与昵称 · \(client) · \(name)"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = activeLevel
        panel.contentView = content
        panel.center()
        let offset = CGFloat(windows.count - 1) * 22
        panel.setFrameOrigin(CGPoint(x: panel.frame.minX + offset, y: panel.frame.minY - offset))
        draft.window = panel
        draft.onSave = { [weak draft, weak desk] in
            guard let draft, let desk, !draft.working else { return }
            desk.refresh()
            guard desk.save(row, details: draft.details, automatic: draft.automaticChange) else {
                draft.warning = "客户端已关闭或资料已更新，请取消后重新打开编辑器。"
                return
            }
            draft.window?.close()
        }
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }
}
