import AppKit

// 检查中途要等待后台任务。主循环必须由 AppKit 接管，否则一个系统事件就会让进程提前以成功状态退出。
@MainActor
func runChecks(_ checks: @escaping @MainActor () async -> Int32) {
    Task { exit(await checks()) }
    NSApplication.shared.run()
}
