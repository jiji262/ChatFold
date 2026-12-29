import Foundation
import CoreGraphics

enum Appearance: String, Codable, CaseIterable {
    case system = "跟随系统"
    case light = "浅色"
    case dark = "深色"
}

struct Preferences: Codable, Equatable {
    var roster = Roster()
    var compact = false
    var minimizePrevious = false
    var hotkeys = true
    var pinSidebar: Bool?
    var autoDock: Bool?
    var showDockBadges: Bool?
    var matchQQProfiles: Bool?
    var sidebarPinned: Bool { pinSidebar ?? false }
    var automaticallyDocks: Bool { autoDock ?? true }
    var showsUnread: Bool { showDockBadges ?? true }
    var appearance = Appearance.system
    var position: CGPoint?
}

final class PreferencesFile {
    let url: URL
    init(url: URL) { self.url = url }

    private var blocked = false

    static var standard: PreferencesFile {
        let root = URL.applicationSupportDirectory.appendingPathComponent("ChatFold", isDirectory: true)
        return PreferencesFile(url: root.appendingPathComponent("preferences.json"))
    }

    func read() throws -> Preferences {
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(Preferences.self, from: data)
        } catch CocoaError.fileReadNoSuchFile {
            return Preferences()
        } catch {
            blocked = true
            throw error
        }
    }

    func write(_ preferences: Preferences) throws {
        guard !blocked else { throw CocoaError(.fileWriteNoPermission) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(preferences).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
