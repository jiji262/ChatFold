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
    private var openings: [Instance: WindowWatcher] = [:]
    private var waitingForClient = false
    var panelVisible = false {
        didSet {
            waitingForClient = false
            if !panelVisible { desk.accounts.stop() }
            updateTracking()
            if panelVisible && !oldValue && heartbeat != nil { refresh() }
        }
    }
    var railDragging = false
    var bringRailForward: () -> Void = {}
    var railOnActiveSpace: () -> Bool = { true }

    var isTracking: Bool { tracking?.isValid == true }
    var canAutoDock: Bool {
        heartbeat != nil && (panelVisible || waitingForClient) && !railDragging && desk.trusted && !desk.quitting
            && !desk.closing && desk.preferences.automaticallyDocks
    }

    func panelClosed() {
        panelVisible = false
        waitingForClient = desk.preferences.automaticallyDocks
    }

    func showForClient() {
        // 用户从客户端重开整组时，不再唤起上次关掉的另一个账号。
        if waitingForClient {
            desk.lastClosed = nil
            panelVisible = true
        }
        bringRailForward()
    }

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
        openings.removeAll()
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
        watchOpenings(instances)
        refreshBadges(instances)
        guard desk.trusted else { return }
        if scan != nil { scanningAgain = true; return }
        let last = desk.sessions
        let identifyMain = canAutoDock
        scan = Task { [weak self] in
            let (found, sessions) = await Task.detached(priority: .utility) {
                let windows = Dictionary(uniqueKeysWithValues: instances.map {
                    ($0, WindowScan.choices(for: $0, identifyMain: identifyMain))
                })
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
            self.dockIfNeeded()
            if self.scanningAgain { self.scanningAgain = false; self.refresh() }
        }
    }

    private func watchOpenings(_ instances: [Instance]) {
        guard canAutoDock else { openings.removeAll(); return }
        openings = openings.filter { desk.live.contains($0.key) }
        for owner in instances where openings[owner] == nil {
            let watcher = WindowWatcher()
            watcher.changed = { [weak self] in self?.refresh() }
            watcher.watchOpenings(owner)
            openings[owner] = watcher
        }
    }

    private func dockIfNeeded() {
        guard canAutoDock, !desk.busy, desk.accountActivity == nil, !wasDragging else { return }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        // 切换桌面可能不触发新的应用激活事件，坐标相同也不能说明侧栏在这里。
        if panelVisible, !railOnActiveSpace(), let owner = desk.selected, owner.pid == front,
           let bound = desk.group.bound(owner) as? ManagedWindow,
           desk.choices[owner]?.contains(where: {
               $0.canDock && !$0.minimized && CFEqual($0.element, bound.element)
           }) == true {
            bringRailForward()
        }
        guard let next = desk.automatic.next(in: desk, front: front),
              panelVisible || next.intent == .foreground else { return }
        desk.automatic.attach(next, in: desk, monitor: self)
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

    // 切回已选账号时立即显示侧栏。外部打开其他账号时重新核对主窗口，再静默切换。
    @objc private func activated(_ event: Notification) {
        updateTracking()
        guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        if canAutoDock, desk.live.contains(where: { $0.pid == app.processIdentifier }) {
            desk.automatic.retry(app.processIdentifier)
            refresh()
        }
        guard isTracking, !desk.preferences.sidebarPinned, !desk.busy, !desk.quitting,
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
