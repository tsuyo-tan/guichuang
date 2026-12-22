import Carbon.HIToolbox

/// Carbon key codes refer to physical keys (ANSI positions), not text input.
struct DesktopShortcut: Hashable, CaseIterable {
    static let commandD = DesktopShortcut(keyCode: UInt32(kVK_ANSI_D), modifiers: UInt32(cmdKey))!
    static let shiftOptionCommandD = DesktopShortcut(keyCode: UInt32(kVK_ANSI_D),
                                                     modifiers: UInt32(shiftKey | optionKey | cmdKey))!
    static let controlOptionCommandD = DesktopShortcut(keyCode: UInt32(kVK_ANSI_D),
                                                       modifiers: UInt32(controlKey | optionKey | cmdKey))!
    static let off = DesktopShortcut()
    static let allCases = [commandD, shiftOptionCommandD, controlOptionCommandD, off]

    let keyCode: UInt32?
    let modifiers: UInt32?

    private init() {
        keyCode = nil
        modifiers = nil
    }

    private static let labels: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E",
        kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J",
        kVK_ANSI_K: "K", kVK_ANSI_L: "L", kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O",
        kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
        kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X", kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
        kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3", kVK_ANSI_4: "4", kVK_ANSI_5: "5",
        kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8", kVK_ANSI_9: "9", kVK_ANSI_0: "0",
    ]

    init?(keyCode: UInt32, modifiers: UInt32) {
        let code = Int(keyCode)
        let flags = Int(modifiers)
        let required = cmdKey | optionKey | controlKey
        guard Self.labels[code] != nil, flags & required != 0,
              flags & ~(required | shiftKey) == 0 else { return nil }
        // Protect quit, lock, logout and capture shortcuts, as well as common
        // single-Command editing and window-management actions.
        if flags & cmdKey != 0 {
            guard code != kVK_ANSI_Q else { return nil }
            if flags & shiftKey != 0, [kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6].contains(code) {
                return nil
            }
            if flags == cmdKey, [kVK_ANSI_A, kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_X, kVK_ANSI_Z,
                                 kVK_ANSI_S, kVK_ANSI_W, kVK_ANSI_H, kVK_ANSI_M].contains(code) {
                return nil
            }
        }
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    init?(rawValue: String) {
        switch rawValue {
        case "commandD": self = .commandD
        case "shiftOptionCommandD": self = .shiftOptionCommandD
        case "controlOptionCommandD": self = .controlOptionCommandD
        case "off": self = .off
        default:
            let fields = rawValue.split(separator: ":", omittingEmptySubsequences: false)
            guard fields.count == 3, fields[0] == "custom",
                  let code = UInt32(fields[1]), let flags = UInt32(fields[2]) else { return nil }
            self.init(keyCode: code, modifiers: flags)
        }
    }

    var rawValue: String {
        guard let keyCode, let modifiers else { return "off" }
        if self == .commandD { return "commandD" }
        if self == .shiftOptionCommandD { return "shiftOptionCommandD" }
        if self == .controlOptionCommandD { return "controlOptionCommandD" }
        return "custom:\(keyCode):\(modifiers)"
    }

    var label: String {
        guard let keyCode, let modifiers, let name = Self.labels[Int(keyCode)] else {
            return bilingual("关闭","Off")
        }
        var result = ""
        if modifiers & UInt32(controlKey) != 0 { result += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { result += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { result += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { result += "⌘" }
        return result + name
    }
}

protocol DesktopKeyRegistry: AnyObject {
    var onEvent: ((UInt32, Bool) -> Bool)? { get set }
    func install(keyCode: UInt32, modifiers: UInt32, id: UInt32) -> Bool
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
        guard let keyCode = choice.keyCode, let modifiers = choice.modifiers else {
            stop()
            return true
        }
        if active?.choice == choice { return true }

        // Keep the previous shortcut alive until the new registration succeeds.
        // Separate IDs also prevent a late release from resetting the new key.
        let id = nextID
        nextID &+= 1
        guard registry.install(keyCode: keyCode, modifiers: modifiers, id: id) else { return false }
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

    func install(keyCode: UInt32, modifiers: UInt32, id: UInt32) -> Bool {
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
        let result = RegisterEventHotKey(keyCode, modifiers, key, target,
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
