import Carbon.HIToolbox

enum Shortcut: UInt32, CaseIterable {
    case previous = 1, next, toggle

    var keyCode: UInt32 {
        switch self {
        case .previous: return UInt32(kVK_LeftArrow)
        case .next: return UInt32(kVK_RightArrow)
        case .toggle: return UInt32(kVK_ANSI_S)
        }
    }

    var label: String {
        switch self {
        case .previous: return "⌃⌥⌘←"
        case .next: return "⌃⌥⌘→"
        case .toggle: return "⌃⌥⌘S"
        }
    }
}

// 只注册指定组合键，不监听通用按键事件。
@MainActor
final class Shortcuts {
    private static let signature: FourCharCode = 0x43464C44
    private var handler: EventHandlerRef?
    private var registered: [EventHotKeyRef] = []
    var pressed: (Shortcut) -> Void = { _ in }
    var active: Bool { !registered.isEmpty }

    func enable() -> Bool {
        if active { return true }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let owner = Unmanaged.passUnretained(self).toOpaque()
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, ptr in
            guard let event, let ptr else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard result == noErr, id.signature == Shortcuts.signature,
                  let shortcut = Shortcut(rawValue: id.id) else { return OSStatus(eventNotHandledErr) }
            let shortcuts = Unmanaged<Shortcuts>.fromOpaque(ptr).takeUnretainedValue()
            MainActor.assumeIsolated { shortcuts.pressed(shortcut) }
            return noErr
        }, 1, &spec, owner, &handler)
        guard result == noErr else { return false }
        for shortcut in Shortcut.allCases where !register(shortcut) {
            disable()
            return false
        }
        return true
    }

    private func register(_ shortcut: Shortcut) -> Bool {
        var handle: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: shortcut.rawValue)
        let modifiers = UInt32(cmdKey | controlKey | optionKey)
        let status = RegisterEventHotKey(shortcut.keyCode, modifiers, id, GetApplicationEventTarget(), 0, &handle)
        guard status == noErr, let handle else { return false }
        registered.append(handle)
        return true
    }

    func disable() {
        for ref in registered { UnregisterEventHotKey(ref) }
        registered.removeAll()
        if let handler { RemoveEventHandler(handler); self.handler = nil }
    }

    deinit {
        for ref in registered { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }
}
