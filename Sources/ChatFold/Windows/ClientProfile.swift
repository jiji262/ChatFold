import AppKit

enum ProfileReadError: LocalizedError {
    case permission, screen, ended, header, manualOnly, changed

    var errorDescription: String? {
        switch self {
        case .permission: return "请先允许叠语使用辅助功能，或导入资料截图。"
        case .screen: return "请在系统设置中允许叠语录制屏幕，再试一次。也可以直接导入资料截图。"
        case .ended: return "此客户端已退出，请重新选择账号。"
        case .header: return "请先打开这个 QQ 的主窗口，确认左上角有头像和昵称，再点识别。"
        case .manualOnly: return "请手动填写昵称、选择头像或导入资料截图。"
        case .changed: return "窗口位置或内容发生变化，请保持窗口可见再试一次。"
        }
    }
}

enum ClientProfile {
    // 只由编辑器中的「打开 QQ 并识别」触发。自动匹配永远不会打开客户端。
    static func openQQ(_ owner: Instance) async throws {
        guard owner.app.kind == .qq, !Task.isCancelled else { throw ProfileReadError.header }
        let outcome = await WindowReopener.request(owner) { !Task.isCancelled }
        guard outcome == .requested || outcome == .existing else { throw ProfileReadError.header }
        let deadline = ContinuousClock.now + .seconds(3)
        repeat {
            try await Task.sleep(for: .milliseconds(120))
            if QQHeader.find(owner) != nil { return }
        } while ContinuousClock.now < deadline
        throw ProfileReadError.header
    }

    static func recognize(_ owner: Instance) async throws -> AccountDetails {
        guard owner.app.kind == .qq else { throw ProfileReadError.manualOnly }
        guard AXIsProcessTrusted() else { throw ProfileReadError.permission }
        guard owner.liveApplication != nil else { throw ProfileReadError.ended }
        try Task.checkCancellation()
        guard let header = QQHeader.find(owner) else { throw ProfileReadError.header }
        return try await recognize(header)
    }

    static func recognize(_ header: QQHeader) async throws -> AccountDetails {
        let image = try await header.region.capture()
        try Task.checkCancellation()
        guard QQHeader.find(header.region.owner) == header else { throw ProfileReadError.changed }
        return AccountDetails.recognized(header.name, photo: image, kind: .qq)
    }
}
