import Carbon.HIToolbox

private final class FakeRegistry: DesktopKeyRegistry {
    var onEvent: ((UInt32, Bool) -> Bool)?
    var keys: [UInt32: (code: UInt32, modifiers: UInt32)] = [:]
    var blocked: UInt32?
    var attempts = 0
    var removals = 0
    var activeID: UInt32 {
        precondition(keys.count == 1)
        return keys.keys.first!
    }

    func install(keyCode: UInt32, modifiers: UInt32, id: UInt32) -> Bool {
        attempts += 1
        guard modifiers != blocked else { return false }
        precondition(keys[id] == nil)
        keys[id] = (keyCode, modifiers)
        return true
    }

    func remove(id: UInt32) {
        precondition(keys.removeValue(forKey: id) != nil)
        removals += 1
    }

    func send(_ id: UInt32, pressed: Bool, handled: Bool = true) {
        precondition(onEvent?(id, pressed) == handled)
    }
}

@main
struct HotKeyTests {
    static func main() {
        precondition(DesktopShortcut.allCases.map(\.modifiers) == [
            UInt32(cmdKey), UInt32(shiftKey | optionKey | cmdKey),
            UInt32(controlKey | optionKey | cmdKey), nil
        ])
        let legacy = ["commandD", "shiftOptionCommandD", "controlOptionCommandD", "off"]
        precondition(DesktopShortcut.allCases.map(\.rawValue) == legacy)
        precondition(legacy.compactMap(DesktopShortcut.init(rawValue:)) == DesktopShortcut.allCases)
        let letter = DesktopShortcut(keyCode: UInt32(kVK_ANSI_E), modifiers: UInt32(optionKey | cmdKey))!
        let digit = DesktopShortcut(keyCode: UInt32(kVK_ANSI_2), modifiers: UInt32(controlKey | shiftKey))!
        precondition(letter.label == "⌥⌘E" && digit.label == "⌃⇧2")
        for shortcut in [letter, digit] { precondition(DesktopShortcut(rawValue: shortcut.rawValue) == shortcut) }
        let duplicate = DesktopShortcut(keyCode: UInt32(kVK_ANSI_D), modifiers: UInt32(cmdKey))
        precondition(duplicate == .commandD && duplicate?.rawValue == "commandD")
        for bad in ["custom:", "custom::", "custom:9:-4", "custom:4294967296:256", "custom:1:256:0",
                    "custom:1:0", "custom:1:512", "custom:1:4294967295", "custom:999:256", "off:"] {
            precondition(DesktopShortcut(rawValue: bad) == nil)
        }
        for (code, flags) in [(kVK_ANSI_Q, cmdKey), (kVK_ANSI_Q, controlKey | cmdKey),
                              (kVK_ANSI_Q, shiftKey | cmdKey), (kVK_ANSI_3, shiftKey | cmdKey),
                              (kVK_ANSI_V, cmdKey), (kVK_Escape, optionKey | cmdKey)] {
            precondition(DesktopShortcut(keyCode: UInt32(code), modifiers: UInt32(flags)) == nil)
        }
        let registry = FakeRegistry()
        var count = 0
        var key: DesktopHotKey? = DesktopHotKey(registry: registry) { count += 1 }

        registry.blocked = DesktopShortcut.shiftOptionCommandD.modifiers
        precondition(!key!.register(.shiftOptionCommandD))
        precondition(registry.keys.isEmpty)
        precondition(key!.register(.commandD))
        let first = registry.activeID
        precondition(registry.keys[first]?.modifiers == UInt32(cmdKey) && registry.keys[first]?.code == UInt32(kVK_ANSI_D))
        registry.send(first, pressed: true)
        registry.send(first, pressed: true)
        registry.send(first + 10, pressed: false, handled: false)
        precondition(key!.register(.commandD))
        precondition(registry.attempts == 2 && count == 1)

        precondition(!key!.register(.shiftOptionCommandD))
        precondition(registry.activeID == first && registry.removals == 0)
        registry.send(first, pressed: true)
        precondition(count == 1)
        registry.send(first, pressed: false)
        registry.send(first, pressed: true)
        precondition(count == 2)

        precondition(key!.register(.controlOptionCommandD))
        let second = registry.activeID
        precondition(first != second && registry.removals == 1)
        registry.send(second, pressed: true)
        registry.send(first, pressed: false, handled: false)
        registry.send(second, pressed: true)
        precondition(count == 3)

        precondition(key!.register(.off))
        key!.stop()
        registry.send(second, pressed: true, handled: false)
        precondition(count == 3 && registry.keys.isEmpty && registry.removals == 2)

        registry.blocked = nil
        precondition(key!.register(.shiftOptionCommandD))
        let third = registry.activeID
        registry.send(third, pressed: true)
        precondition(count == 4)
        precondition(key!.register(letter))
        let fourth = registry.activeID
        precondition(registry.keys[fourth]?.code == letter.keyCode)
        registry.blocked = digit.modifiers
        precondition(!key!.register(digit))
        precondition(registry.activeID == fourth)
        registry.send(third, pressed: false, handled: false)
        registry.send(fourth, pressed: true)
        precondition(count == 5)
        registry.blocked = nil
        precondition(key!.register(digit))
        let fifth = registry.activeID
        precondition(registry.keys[fifth]?.code == digit.keyCode)
        key = nil
        registry.send(fifth, pressed: true, handled: false)
        precondition(registry.keys.isEmpty && registry.removals == 5)
        print("HotKeyTests passed (fake registry only)")
    }
}
