import Carbon.HIToolbox

enum DesktopShortcut: String, CaseIterable {
    case commandD, shiftOptionCommandD, controlOptionCommandD, off

    var label: String {
        switch self {
        case .commandD: return "⌘D"
        case .shiftOptionCommandD: return "⌥⇧⌘D"
        case .controlOptionCommandD: return "⌃⌥⌘D"
        case .off: return bilingual("关闭","Off")
        }
    }

    var modifiers: UInt32? {
        switch self {
        case .commandD: return UInt32(cmdKey)
        case .shiftOptionCommandD: return UInt32(shiftKey | optionKey | cmdKey)
        case .controlOptionCommandD: return UInt32(controlKey | optionKey | cmdKey)
        case .off: return nil
        }
    }
}

protocol DesktopKeyRegistry: AnyObject {
    var onEvent: ((UInt32, Bool) -> Bool)? { get set }
    func install(modifiers: UInt32, id: UInt32) -> Bool
    func remove(id: UInt32)
}

/// Use from the application's main thread, as required by Carbon.
final class DesktopHotKey {
    private let registry: DesktopKeyRegistry
    private let action: () -> Void
    private var active: (choice: DesktopShortcut, id: UInt32)?
    private var nextID: UInt32 = 1
    private var held = false

    convenience init(action: @escaping () -> Void) {
        self.init(registry: CarbonDesktopKeys(), action: action)
    }

    init(registry: DesktopKeyRegistry, action: @escaping () -> Void) {
        self.registry = registry
        self.action = action
        registry.onEvent = { [weak self] id, pressed in
            guard let self, self.active?.id == id else { return false }
            let firstPress = pressed && !self.held
            self.held = pressed
            if firstPress { self.action() }
            return true
        }
    }

    @discardableResult
    func register(_ choice: DesktopShortcut) -> Bool {
        guard let modifiers = choice.modifiers else {
            stop()
            return true
        }
        if active?.choice == choice { return true }

        // Keep the previous shortcut alive until the new registration succeeds.
        // Separate IDs also prevent a late release from resetting the new key.
        let id = nextID
        nextID &+= 1
        guard registry.install(modifiers: modifiers, id: id) else { return false }
        stop()
        active = (choice, id)
        return true
    }

    func stop() {
        guard let previous = active else { return }
        active = nil
        held = false
        registry.remove(id: previous.id)
    }

    deinit { stop() }
}

private final class CarbonDesktopKeys: DesktopKeyRegistry {
    var onEvent: ((UInt32, Bool) -> Bool)?
    private var handler: EventHandlerRef?
    private var keys: [UInt32: EventHotKeyRef] = [:]
    private static let signature: OSType = 0x444D5044  // DMPD

    func install(modifiers: UInt32, id: UInt32) -> Bool {
        guard let target = GetApplicationEventTarget() else { return false }
        if handler == nil {
            var events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
            }
            let result = InstallEventHandler(target, { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var key = EventHotKeyID()
                let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
                guard result == noErr, key.signature == CarbonDesktopKeys.signature else {
                    return OSStatus(eventNotHandledErr)
                }
                let registry = Unmanaged<CarbonDesktopKeys>.fromOpaque(context).takeUnretainedValue()
                let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                return registry.onEvent?(key.id, pressed) == true ? noErr : OSStatus(eventNotHandledErr)
            }, events.count, &events, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard result == noErr else { return false }
        }
        var ref: EventHotKeyRef?
        let key = EventHotKeyID(signature: Self.signature, id: id)
        let result = RegisterEventHotKey(UInt32(kVK_ANSI_D), modifiers, key, target,
                                         OptionBits(kEventHotKeyExclusive), &ref)
        guard result == noErr, let ref else {
            removeHandlerIfIdle()
            return false
        }
        keys[id] = ref
        return true
    }

    func remove(id: UInt32) {
        if let ref = keys.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
        removeHandlerIfIdle()
    }

    private func removeHandlerIfIdle() {
        guard keys.isEmpty, let handler else { return }
        RemoveEventHandler(handler)
        self.handler = nil
    }
}
