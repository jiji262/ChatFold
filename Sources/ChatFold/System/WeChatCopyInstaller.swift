import AppKit
import Darwin

extension WeChatCopies {
    func install(from source: URL, replacing old: WeChatCopy? = nil,
                 reserving reserved: Set<URL> = []) throws -> WeChatCopy {
        try WeChatCopySigning.verifySource(source)
        try makeDirectory(root, parents: true)
        return try withLock {
            if let old { try checkIdle(old) }
            let number = nextNumber(reserving: reserved)
            let target = old?.app.url ?? root.appendingPathComponent(Self.name(number), isDirectory: true)
            let staging = root.appendingPathComponent(".prepare-\(UUID().uuidString)", isDirectory: true)
            try makeDirectory(staging, parents: false)
            defer { try? FileManager.default.removeItem(at: staging) }
            let app = staging.appendingPathComponent(target.lastPathComponent, isDirectory: true)
            try FileManager.default.copyItem(at: source, to: app)
            try WeChatCopySigning.prepare(app, id: old?.id ?? UUID())
            guard let ready = Self(root: staging).list().first else { throw CopyIssue.invalidCopy }
            if let old { try validateUpdate(old, to: ready) }
            try publish(app, at: target, replacing: old != nil)
            return WeChatCopy(app: ClientApp(kind: .wechat, url: target.standardizedFileURL),
                              id: ready.id, version: ready.version, build: ready.build)
        }
    }

    func validateForLaunch(_ copy: WeChatCopy) throws {
        guard isCurrent(copy) else { throw CopyIssue.changed }
        try WeChatCopySigning.verifyCopy(copy.app.url, id: copy.id)
        guard isCurrent(copy) else { throw CopyIssue.changed }
    }

    func withLock<T>(_ operation: () throws -> T) throws -> T {
        let fd = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw CopyIssue.unsafeFolder }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw CopyIssue.busy }
        return try operation()
    }

    private func makeDirectory(_ url: URL, parents: Bool) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: parents,
                                                attributes: [.posixPermissions: 0o700])
        guard Self.realDirectory(url) else { throw CopyIssue.unsafeFolder }
    }

    private func validateUpdate(_ old: WeChatCopy, to fresh: WeChatCopy) throws {
        guard fresh.build.compare(old.build, options: .numeric) != .orderedAscending else {
            throw CopyIssue.newerCopy
        }
        try checkIdle(old)
    }

    private func publish(_ staged: URL, at target: URL, replacing: Bool) throws {
        // 同一文件系统原子交换。新建不覆盖已有文件，更新失败时原程序包保持原位。
        let mode = replacing ? RENAME_SWAP : RENAME_EXCL
        guard Self.realDirectory(root), contains(target) else { throw CopyIssue.unsafeFolder }
        guard renamex_np(staged.path, target.path, UInt32(mode)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
