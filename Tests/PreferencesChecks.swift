import Foundation
#if !STANDALONE
@testable import ChatFold
#endif

extension Suite {
    func persistence() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let path = folder.appendingPathComponent("settings.json")
        let store = PreferencesFile(url: path)
        defer {
            try? FileManager.default.removeItem(at: path)
            try? FileManager.default.removeItem(at: folder)
        }
        do {
            var config = try store.read()
            expect(!config.compact && !config.minimizePrevious, "初次启动不自动最小化其他窗口")
            config.compact = true
            config.appearance = .dark
            _ = config.roster.synchronize([instance("WeChat", 201)])
            try store.write(config)
            let loaded = try PreferencesFile(url: path).read()
            expect(loaded == config, "独立配置目录首次保存并跨启动恢复")
            expect(loaded.automaticallyDocks, "旧设置缺少自动吸附选项时默认开启")
            config.autoDock = false
            try store.write(config)
            expect(try store.read().automaticallyDocks == false, "关闭自动吸附后重启仍关闭")
            let permissions = try FileManager.default.attributesOfItem(atPath: path.path)[.posixPermissions] as? NSNumber
            expect(permissions?.intValue == 0o600, "个人资料设置文件仅当前用户可读写")
            let invalid = Data("not json".utf8)
            try invalid.write(to: path)
            let damaged = PreferencesFile(url: path)
            expect((try? damaged.read()) == nil, "损坏的设置不会伪装成首次使用")
            try? damaged.write(config)
            let original = try Data(contentsOf: path)
            expect(original == invalid, "保护损坏的旧设置，避免直接覆盖")
        } catch { expect(false, "设置读写失败 \(error)") }
    }
}
