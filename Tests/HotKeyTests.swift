import Carbon.HIToolbox

private final class FakeRegistry: DesktopKeyRegistry {
    var onEvent: ((UInt32, Bool) -> Bool)?
    var keys: [UInt32: UInt32] = [:]
    var blocked: UInt32?
    var attempts = 0
    var removals = 0
    var activeID: UInt32 {
        precondition(keys.count == 1)
        return keys.keys.first!
    }

    func install(modifiers: UInt32, id: UInt32) -> Bool {
        attempts += 1
        guard modifiers != blocked else { return false }
        precondition(keys[id] == nil)
        keys[id] = modifiers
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
        let registry = FakeRegistry()
        var count = 0
        var key: DesktopHotKey? = DesktopHotKey(registry: registry) { count += 1 }

        registry.blocked = DesktopShortcut.shiftOptionCommandD.modifiers
        precondition(!key!.register(.shiftOptionCommandD))
        precondition(registry.keys.isEmpty)
        precondition(key!.register(.commandD))
        let first = registry.activeID
        precondition(registry.keys[first] == UInt32(cmdKey))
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
        key = nil
        registry.send(third, pressed: true, handled: false)
        precondition(registry.keys.isEmpty && registry.removals == 3)
        print("HotKeyTests passed (fake registry only)")
    }
}
