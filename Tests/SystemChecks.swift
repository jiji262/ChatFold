#if !CORE_ONLY
import AppKit
import ImageIO
#if !STANDALONE
@testable import ChatFold
#endif

extension Suite {
    func unknownState() {
        let el = AXUIElementCreateApplication(getpid())
        let missing: Bool? = el.flag("AXChatFoldNonexistent")
        expect(missing == nil, "无法读取状态时不得当作明确的 false")
    }

    func processExit() {
        guard let born = NSRunningApplication.start(of: getpid()) else { return expect(false, "读取进程启动时间") }
        let app = instance("QQ", 1).app
        expect(!Instance(app: app, pid: getpid(), born: born).hasExited, "仍在运行的进程不算退出")
        expect(Instance(app: app, pid: getpid(), born: born - 1).hasExited, "PID 被新进程复用时，原进程已退出")
        expect(instance("QQ", 1).vacated.hasExited, "没有对应进程的账号视为已退出")
        expect(instance("QQ", 1).hasExited, "重启后旧 PID 被系统进程占用，也视为已退出")
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try? child.run()
        child.waitUntilExit()
        expect(Instance(app: app, pid: child.processIdentifier, born: born).hasExited, "进程结束后立即可知")
    }

    func avatars() {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).png")
        defer { try? FileManager.default.removeItem(at: path) }
        do {
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 720, pixelsHigh: 360,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0)
            guard let data = rep?.representation(using: .png, properties: [:]) else {
                return expect(false, "生成测试用头像")
            }
            try data.write(to: path)
            let encoded = try AvatarImage.read(path)
            let image = NSBitmapImageRep(data: encoded)
            expect(image?.pixelsWide == 192 && image?.pixelsHigh == 96, "头像只保留等比小图")
            try Data([1, 2, 3]).write(to: path)
            expect((try? AvatarImage.read(path)) == nil, "无法解码的头像不能覆盖旧图")
        } catch { expect(false, "头像载入失败") }
    }

    func shortcuts() {
        let keys = Shortcuts()
        expect(keys.enable(), "注册三个全局快捷键")
        keys.disable()
        expect(keys.enable(), "停用后可重新注册快捷键")
        keys.disable()
    }
}
#endif
