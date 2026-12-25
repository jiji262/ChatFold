import AppKit

@MainActor
enum ClientCatalog {
    static func running() -> [Instance] {
        NSWorkspace.shared.runningApplications.compactMap { process -> Instance? in
            guard !process.isTerminated, process.activationPolicy != .prohibited,
                  let url = process.bundleURL, let start = process.instanceStart,
                  let kind = ClientKind.match(process.bundleIdentifier, process.executableURL?.lastPathComponent)
            else { return nil }
            let app = ClientApp(kind: kind, url: url.standardizedFileURL)
            return Instance(app: app, pid: process.processIdentifier, born: start)
        }.sorted {
            if $0.app.kind != $1.app.kind { return $0.app.kind == .wechat }
            if $0.app.url != $1.app.url {
                return $0.app.displayName.localizedStandardCompare($1.app.displayName) == .orderedAscending
            }
            return $0.born < $1.born
        }
    }

    static func recognize(_ url: URL) -> ClientApp? {
        guard url.isFileURL, url.pathExtension.lowercased() == "app",
              let bundle = Bundle(url: url),
              let kind = ClientKind.match(bundle.bundleIdentifier, bundle.executableURL?.lastPathComponent)
        else { return nil }
        return ClientApp(kind: kind, url: url.standardizedFileURL)
    }

    static func installed(copies: [WeChatCopy] = WeChatCopies.shared.list()) -> [ClientApp] {
        let manager = FileManager.default
        let folders = manager.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
        let urls = folders.flatMap {
            (try? manager.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        }
        // 启动菜单仅展示应用目录与已运行的副本，避免误开归档中的旧安装。
        let apps = urls.compactMap(recognize) + running().map(\.app) + copies.map(\.app)
        return Set(apps).sorted {
            if $0.kind != $1.kind { return $0.kind == .wechat }
            return $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }
    }

    static func original(_ app: ClientApp) -> Bool {
        app.kind.isOriginal(Bundle(url: app.url)?.bundleIdentifier)
    }

    static func originalApps() -> [ClientApp] {
        installed(copies: []).filter(original)
    }

    static func open(_ app: ClientApp) async throws -> NSRunningApplication {
        guard recognize(app.url) == app else { throw LaunchIssue.changed }
        let options = NSWorkspace.OpenConfiguration()
        options.createsNewApplicationInstance = false
        options.allowsRunningApplicationSubstitution = false
        options.addsToRecentItems = false
        let process = try await NSWorkspace.shared.openApplication(at: app.url, configuration: options)
        guard !process.isTerminated, process.bundleURL?.standardizedFileURL.path == app.url.path else {
            throw LaunchIssue.closed
        }
        return process
    }
}

enum LaunchIssue: LocalizedError {
    case changed, closed, unsupported

    var errorDescription: String? {
        switch self {
        case .changed: return "客户端已移动或发生变化，请重新选择。"
        case .closed: return "客户端未能保持运行。请检查系统提示及客户端版本，分身可以从管理菜单更新。"
        case .unsupported: return "请选择对应的微信或 QQ 原版应用。"
        }
    }
}
