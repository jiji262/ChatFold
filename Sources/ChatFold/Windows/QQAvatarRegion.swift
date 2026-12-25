import AppKit
import ScreenCaptureKit

struct QQAvatarRegion: Equatable, Sendable {
    let owner: Instance
    let frame: CGRect
    let area: CGRect

    func capture() async throws -> CGImage {
        guard owner.app.kind == .qq else { throw ProfileReadError.manualOnly }
        guard CGPreflightScreenCaptureAccess() else { throw ProfileReadError.screen }
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let matches = content.windows.filter {
            $0.owningApplication?.processID == owner.pid && $0.frame == frame && $0.windowLayer == 0
        }
        guard matches.count == 1, let window = matches.first, owner.liveApplication != nil,
              CGRect(origin: .zero, size: frame.size).contains(area) else { throw ProfileReadError.changed }
        try Task.checkCancellation()
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let output = SCStreamConfiguration()
        output.showsCursor = false
        output.ignoreShadowsSingleWindow = true
        output.sourceRect = area
        let scale = 2
        output.width = Int(area.width) * scale
        output.height = Int(area.height) * scale
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: output)
    }
}
