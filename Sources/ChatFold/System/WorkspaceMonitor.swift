import AppKit

@MainActor
final class WorkspaceMonitor: NSObject {
    private let desk: Desk
    private let running: @MainActor () -> [Instance]
    private var scan: Task<Void, Never>?
    private var badgeScan: Task<Void, Never>?
    private var heartbeat: Timer?
    private var tracking: Timer?
    private var scanningAgain = false
    private var wasDragging = false
    private var motion: DispatchWorkItem?
    var panelVisible = false {
        didSet {
            if !panelVisible { desk.accounts.stop() }
            updateTracking()
        }
    }
    var railDragging = false
    var bringRailForward: () -> Void = {}

    var isTracking: Bool { tracking?.isValid == true }

    init(_ desk: Desk, running: @escaping @MainActor () -> [Instance] = { ClientCatalog.running() }) {
        self.desk = desk
        self.running = running
        super.init()
    }

    func start() {
        desk.refresh = { [weak self] in self?.refresh() }
        desk.watcher.changed = { [weak self] in self?.settle() }
        let workspace = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                      NSWorkspace.didUnhideApplicationNotification, NSWorkspace.didWakeNotification,
                      NSWorkspace.activeSpaceDidChangeNotification] {
            workspace.addObserver(self, selector: #selector(refresh), name: event, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(displaysChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        workspace.addObserver(self, selector: #selector(activated),
                              name: NSWorkspace.didActivateApplicationNotification, object: nil)
        heartbeat = Timer.scheduledTimer(timeInterval: 2.5, target: self, selector: #selector(refresh),
                                         userInfo: nil, repeats: true)
        heartbeat?.tolerance = 0.35
        refresh()
    }

    func stop() {
        heartbeat?.invalidate()
        heartbeat = nil
        updateTracking()
        scan?.cancel()
        scan = nil
        badgeScan?.cancel()
        badgeScan = nil
        desk.accounts.stop()
        motion?.cancel()
        desk.watcher.watch(nil)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
    }

    @objc func refresh() {
        desk.setTrust(AXIsProcessTrusted())
        updateTracking()
        guard !desk.busy else { return }
        let instances = running()
        desk.syncInstances(instances)
        refreshBadges(instances)
        guard desk.trusted else { return }
        if scan != nil { scanningAgain = true; return }
        let last = desk.sessions
        scan = Task { [weak self] in
            let (found, sessions) = await Task.detached(priority: .utility) {
                let windows = Dictionary(uniqueKeysWithValues: instances.map { ($0, WindowScan.choices(for: $0)) })
                return (windows, ClientSession.states(windows, last: last))
            }.value
            guard let self, !Task.isCancelled else { return }
            self.scan = nil
            if !self.desk.busy {
                self.desk.scanned(found, sessions: sessions)
                if self.panelVisible { self.desk.accounts.inspect(self.desk) }
                self.updateTracking()
            }
            self.align(constrain: false)
            if self.scanningAgain { self.scanningAgain = false; self.refresh() }
        }
    }

    // 读取状态项可能遇到无响应的客户端，不能拖慢窗口探测和切换。
    private func refreshBadges(_ instances: [Instance]) {
        guard desk.trusted, desk.preferences.showsUnread, !instances.isEmpty else {
            badgeScan?.cancel()
            badgeScan = nil
            return
        }
        guard badgeScan == nil else { return }
        badgeScan = Task { [weak self] in
            let (labels, status) = await Task.detached(priority: .utility) {
                let numbers = ClientStatus.numbers(for: instances)
                let groups = Dictionary(grouping: instances, by: \.app)
                let unique = instances.filter { numbers[$0] == nil && groups[$0.app]?.count == 1 }
                return (DockReader.labels(for: Set(unique)), numbers)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.badgeScan = nil
            guard self.desk.live == Set(instances) else { return }
            self.desk.badges(labels, status: status)
        }
    }

    @objc private func displaysChanged() {
        if desk.selected == nil { desk.layoutChanged(nil) }
        settle()
    }

    private func settle() {
        motion?.cancel()
        let action = DispatchWorkItem { [weak self] in self?.align(constrain: true) }
        motion = action
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(100), execute: action)
    }

    // 只在用户切回已贴合的客户端时提升一次，后台扫描不能改变窗口前后顺序。
    @objc private func activated(_ event: Notification) {
        updateTracking()
        guard isTracking, !desk.preferences.sidebarPinned, !desk.busy, !desk.quitting,
              let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              desk.selected?.liveApplication == app,
              let pair = desk.group.follow(in: desk.layout, constrain: false) else { return }
        desk.layoutChanged(pair.rail)
        bringRailForward()
    }

    // AX 通知负责静止后的对齐，只有在拖动目标处于前台时才补充实时跟随。
    private func updateTracking() {
        guard heartbeat != nil, panelVisible, desk.trusted, let active = desk.selected,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == active.pid else {
            tracking?.invalidate()
            tracking = nil
            wasDragging = false
            return
        }
        guard !isTracking else { return }
        let poll = Timer(timeInterval: 1.0 / 25, target: self, selector: #selector(duringDrag),
                         userInfo: nil, repeats: true)
        RunLoop.main.add(poll, forMode: .common)
        tracking = poll
    }

    @objc private func duringDrag() {
        guard let selected = desk.selected, panelVisible, !desk.busy, !railDragging else { return }
        guard NSEvent.pressedMouseButtons & 1 != 0 else {
            if wasDragging { wasDragging = false; settle() }
            return
        }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == selected.pid else { return }
        wasDragging = true
        align(constrain: false)
    }

    func align(constrain: Bool) {
        guard desk.trusted, !desk.busy, panelVisible, !railDragging,
              let active = desk.group.active, active.liveApplication?.isHidden == false,
              let pair = desk.group.follow(in: desk.layout, constrain: constrain && !wasDragging) else { return }
        desk.layoutChanged(pair.rail)
    }
}
