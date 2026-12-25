import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class ProfileDraft: ObservableObject {
    let profile: Profile
    let openQQ: Bool
    @Published var name: String
    @Published var avatar: Data?
    @Published var automatic: Bool
    @Published var warning: String?
    @Published var note: String?
    @Published var screenshot: CardPhoto?
    @Published var working = false
    @Published var needsRecording = false
    weak var window: NSWindow?
    var onSave: () -> Void = {}
    private weak var desk: Desk?
    private var signature: Data?
    private var operation: Task<Void, Never>?
    private let initialAutomatic: Bool

    init(_ profile: Profile, desk: Desk? = nil) {
        self.profile = profile
        self.desk = desk
        openQQ = profile.instance.app.kind == .qq && desk?.choices[profile.instance]?.isEmpty == true
        let initial = desk?.display(profile) ?? profile
        name = initial.alias
        avatar = initial.avatar
        signature = initial.signature
        initialAutomatic = profile.instance.app.kind == .qq && desk?.preferences.matchQQProfiles == true
        automatic = initialAutomatic
    }

    var kind: ClientKind { profile.instance.app.kind }
    var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var details: AccountDetails { AccountDetails(name: clean, avatar: avatar, signature: signature) }
    var automaticChange: Bool? { kind == .qq && automatic != initialAutomatic ? automatic : nil }

    func setAutomatic(_ enabled: Bool) {
        guard kind == .qq else { return }
        if enabled && !authorizeRecognition() { return }
        automatic = enabled
        warning = nil
        note = enabled ? "保存后将从已打开的 QQ 顶栏识别头像。同名同头像时请手动选择已存资料。" : "保存后停止自动识别头像。"
    }

    private func authorizeRecognition() -> Bool {
        guard AXIsProcessTrusted() else { fail(ProfileReadError.permission); return false }
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            needsRecording = true
            fail(ProfileReadError.screen)
            return false
        }
        needsRecording = false
        return true
    }

    func selectImage(asCard: Bool) {
        guard let window, !working else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = asCard ? "识别资料" : "使用头像"
        panel.message = asCard ? "选择只含本人资料的截图，图片仅在本机处理。" : nil
        panel.beginSheetModal(for: window) { [weak self] result in
            guard result == .OK, let url = panel.url, let self else { return }
            if asCard { self.readCard(url) }
            else { self.chooseAvatar(url) }
        }
    }

    func recognize() {
        guard kind == .qq, !working, desk?.quitting != true, authorizeRecognition() else { return }
        let owner = profile.instance
        let open = openQQ
        start()
        operation = Task { [weak self] in
            do {
                if open { try await ClientProfile.openQQ(owner) }
                let result = try await ClientProfile.recognize(owner)
                guard !Task.isCancelled, let self else { return }
                self.screenshot = nil
                self.apply(result)
            } catch {
                if !Task.isCancelled { self?.fail(error) }
            }
        }
    }

    func cancel() {
        operation?.cancel()
        operation = nil
        screenshot = nil
    }

    private func start() {
        warning = nil
        note = nil
        needsRecording = false
        working = true
    }

    private func fail(_ error: Error) {
        working = false
        warning = (error as? ProfileReadError)?.errorDescription ?? "识别失败，请确认资料页可见，或尝试导入资料截图。"
    }

    private func readCard(_ url: URL) {
        start()
        let client = kind
        operation = Task { [weak self] in
            do {
                let photo = try await Task.detached(priority: .userInitiated) {
                    try CardPhoto.read(url, kind: client)
                }.value
                if !Task.isCancelled { self?.importCard(photo) }
            } catch {
                guard !Task.isCancelled else { return }
                self?.working = false
                self?.warning = "未能读取截图，请选择一张清晰的图片。"
            }
        }
    }

    func importCard(_ photo: CardPhoto) {
        working = false
        guard photo.kind == kind else { warning = "请选择此客户端的资料截图。"; return }
        screenshot = photo
        guard let details = photo.suggestion else {
            warning = "没找到完整资料。可手动框选头像并填写昵称，或换一张带账号行的截图。"
            return
        }
        apply(details)
    }

    private func apply(_ result: AccountDetails) {
        working = false
        warning = nil
        signature = result.signature
        let old = desk?.matching(profile, details: result)
        name = old?.alias ?? result.name
        avatar = old?.avatar ?? result.avatar
        note = old == nil ? "请核对昵称和头像，确认后保存。" : "已匹配到之前保存的资料，请核对后保存。"
        if avatar == nil { note = "已识别昵称。请框选头像或单独选择图片。" }
    }

    private func chooseAvatar(_ url: URL) {
        do {
            avatar = try AvatarImage.read(url)
            warning = nil
            note = "已更新头像，保存后生效。"
        } catch { warning = "无法读取这张图片，请选择其他图片。" }
    }

    func useCrop(_ rect: CGRect) {
        guard let image = screenshot?.image, rect.width == rect.height, rect.width > 0,
              CGRect(x: 0, y: 0, width: image.width, height: image.height).contains(rect),
              let part = image.cropping(to: rect), let data = AvatarImage.png(part) else {
            warning = "请在截图内框选正方形头像。"
            return
        }
        avatar = data
        if screenshot?.layout == nil { signature = nil }
        warning = nil
        note = "已调整头像，保存后生效。"
    }
}
