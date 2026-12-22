import Foundation

private final class Model: DesktopWindows {
    var items: [ManagedWindow] = []
    var unable = Set<WindowKey>()
    var activated: WindowKey?
    var focused: WindowKey?
    var batches: [[WindowKey]] = []
    var requests: [(WindowKey,Bool)] = []
    var retained = Set<WindowKey>()
    var excluded = Set<pid_t>()
    func focusedWindow(for pid:pid_t) -> WindowKey? { focused?.pid == pid ? focused : nil }
    func retainWindows(_ keys: Set<WindowKey>) { retained = keys }
    func updateExcluded(_ ids: Set<String>) -> Set<pid_t> {
        let previous = excluded
        excluded = Set(ids.compactMap { pid_t($0) })
        return excluded.subtracting(previous)
    }

    func load(_ states: [(Int32, UInt32, Bool)]) {
        items = states.map { ManagedWindow(key: .init(pid:$0.0, id:$0.1), minimized:$0.2) }
    }
    func snapshot(only pid: pid_t?) -> [ManagedWindow] {
        items.filter { !excluded.contains($0.key.pid) && (pid == nil || $0.key.pid == pid) }
    }
    func set(_ keys:[WindowKey], minimized:Bool) -> Set<WindowKey> {
        if !minimized { batches.append(keys) }
        var changed = Set<WindowKey>()
        for key in keys where !unable.contains(key) && !excluded.contains(key.pid) {
            guard let i = items.firstIndex(where: { $0.key == key }) else { continue }
            guard items[i].minimized != minimized else { continue }
            items[i].minimized = minimized
            requests.append((key,minimized))
            changed.insert(key)
        }
        return changed
    }
    func activate(_ key:WindowKey) { activated = key }
    var flags:[Bool] { items.map(\.minimized) }
}

@main enum WindowTests {
    static func main() {
        let os = Model()
        let actions = WindowSwitch(os:os)
        os.load([(50,101,false),(50,102,false),(50,103,true),(60,104,false)])
        actions.dockClick(pid:50, wasFront:true, before:[101,102])
        precondition(os.flags == [true,true,true,false])
        // The Dock itself may have already deminiaturized one window by mouse-up.
        os.items[0].minimized = false
        actions.dockClick(pid:50, wasFront:true, before:[])
        precondition(os.flags == [false,false,true,false])
        actions.dockClick(pid:50, wasFront:false, before:[101,102])
        precondition(os.flags == [false,false,true,false])
        actions.dockClick(pid:50, wasFront:false, before:[])
        precondition(os.flags == [false,false,true,false])
        print("PASS active app, native partial reopen, inactive mixed windows")
        actions.toggleDesktop()
        precondition(os.flags == [true,true,true,true])
        os.items.removeLast()
        actions.toggleDesktop()
        precondition(os.flags == [false,false,true] && os.activated?.id == 101)
        print("PASS desktop round trip, original focus, closed and previously minimized windows")
        os.unable.insert(os.items[1].key)
        actions.toggleDesktop()
        precondition(os.flags == [true,false,true])
        os.items[1].minimized = true
        actions.toggleDesktop()
        precondition(os.flags == [false,true,true])
        os.unable.removeAll()
        print("PASS only successful changes enter the restore set")
        os.load([(50,101,false),(60,201,false)])
        actions.toggleDesktop()
        actions.dockClick(pid:50, wasFront:false, before:[])
        precondition(os.flags == [false,true])
        actions.restoreDesktop()
        precondition(os.flags == [false,false])
        for _ in 0..<100 {
            actions.dockClick(pid:50, wasFront:true, before:[101])
            actions.dockClick(pid:60, wasFront:true, before:[201])
            precondition(os.flags == [true,true])
            actions.dockClick(pid:60, wasFront:false, before:[])
            actions.dockClick(pid:50, wasFront:true, before:[])
            precondition(os.flags == [false,false])
        }
        print("PASS independent consecutive Dock actions, 100 cycles")
        os.load([(50,9,true),(50,10,true)])
        actions.dockClick(pid:50, wasFront:true, before:[])
        precondition(os.flags == [false,false])
        actions.toggleDesktop()
        actions.forget(pid:50)
        actions.restoreDesktop()
        precondition(os.flags == [true,true])
        print("PASS previously all minimized, process exit and invalidation")
        os.load([(50,101,false),(60,201,false)])
        actions.toggleDesktop()
        os.unable.insert(os.items[0].key)
        actions.toggleDesktop()
        precondition(os.flags == [true,false] && actions.desktop == [os.items[0].key])
        os.unable.removeAll()
        actions.toggleDesktop()
        precondition(os.flags == [false,false] && actions.desktop.isEmpty)
        actions.toggleDesktop()
        os.items[0].minimized = false
        os.items[1].minimized = false
        actions.toggleDesktop()
        precondition(os.flags == [true,true])
        print("PASS retry failed restore, manual reopen, hidden app with mixed windows")
        actions.clearForNewSpace()
        os.load([(60,205,false),(50,101,false),(50,102,false),(90,301,true)])
        os.focused = os.items[2].key
        actions.toggleDesktop(frontmost:50)
        precondition(actions.desktop.first == os.focused)
        actions.toggleDesktop(frontmost:60)
        precondition(os.flags == [false,false,false,true] && os.activated == os.focused)
        precondition(os.batches.last == [os.items[2].key])
        os.focused = .init(pid:50,id:999)
        actions.toggleDesktop(frontmost:50)
        actions.toggleDesktop()
        precondition(os.activated == os.items[1].key)
        print("PASS actual front app and focused window restored last, independent of layer order")

        os.activated = nil
        os.batches = []
        actions.toggleDesktop(frontmost:50, refocus:false)
        actions.toggleDesktop(frontmost:60, refocus:false)
        precondition(os.flags == [false,false,false,true] && os.activated == nil && os.batches.count == 1)
        actions.toggleDesktop()
        precondition(actions.restoreDesktop(refocus:false) && os.activated == nil)
        print("PASS optional restore without foregrounding an application")

        os.load([(50,101,false),(50,102,false),(50,103,true),(60,201,false)])
        actions.dockClick(pid:50, wasFront:true, before:[102,101], frontOnly:true)
        precondition(os.flags == [false,true,true,false])
        actions.dockClick(pid:50, wasFront:true, before:[101], frontOnly:true)
        precondition(os.flags == [false,false,true,false] && os.activated == os.items[1].key)
        actions.dockClick(pid:50, wasFront:true, before:[102,101], frontOnly:true)
        os.items[1].minimized = false // Native Dock restored the target after mouse-down.
        actions.dockClick(pid:50, wasFront:true, before:[101], frontOnly:true)
        precondition(os.flags == [false,false,true,false] && os.retained.isEmpty)
        actions.dockClick(pid:50, wasFront:false, before:[102,101], frontOnly:true)
        precondition(os.flags == [false,false,true,false])
        print("PASS front-only Dock click uses press order and handles native reopen")

        actions.dockClick(pid:50, wasFront:true, before:[102,101], frontOnly:true)
        // A fast second click can have the same press-time snapshot as the first.
        actions.dockClick(pid:50, wasFront:true, before:[102,101], frontOnly:true)
        precondition(os.flags == [false,false,true,false] && os.retained.isEmpty)
        actions.dockClick(pid:50, wasFront:true, before:[102,101], frontOnly:true)
        os.unable.insert(os.items[1].key)
        actions.dockClick(pid:50, wasFront:true, before:[101], frontOnly:true)
        precondition(os.flags == [false,true,true,false] && os.retained == [os.items[1].key])
        os.unable.removeAll()
        actions.dockClick(pid:50, wasFront:true, before:[101], frontOnly:true)
        precondition(os.flags == [false,false,true,false] && os.retained.isEmpty)
        print("PASS rapid single-window clicks and retry without minimizing siblings")

        actions.dockClick(pid:50, wasFront:true, before:[102,101], frontOnly:true)
        actions.toggleDesktop()
        precondition(os.flags == [true,true,true,true])
        actions.dockClick(pid:50, wasFront:false, before:[], frontOnly:true)
        precondition(os.flags == [false,true,true,true])
        actions.dockClick(pid:50, wasFront:true, before:[101], frontOnly:true)
        precondition(os.flags == [false,false,true,true])
        actions.toggleDesktop()
        precondition(os.flags == [false,false,true,false] && os.retained.isEmpty)
        print("PASS single Dock and desktop groups remain independent for the same app")

        actions.dockClick(pid:50, wasFront:true, before:[102,101], frontOnly:true)
        actions.toggleDesktop()
        actions.updateExcluded(["50"])
        precondition(actions.desktop == [os.items[3].key] && os.retained == [os.items[3].key])
        actions.toggleDesktop()
        actions.dockClick(pid:50, wasFront:false, before:[])
        precondition(os.flags == [true,true,true,false] && os.retained.isEmpty)
        os.items[0].minimized = false
        actions.toggleDesktop()
        precondition(os.flags == [false,true,true,true])
        actions.toggleDesktop()
        actions.updateExcluded([])
        actions.dockClick(pid:50, wasFront:true, before:[101], frontOnly:true)
        precondition(os.flags == [true,true,true,false])
        actions.dockClick(pid:50, wasFront:false, before:[], frontOnly:true)
        precondition(os.flags == [false,true,true,false] && os.retained.isEmpty)
        print("PASS live exclusions drop only the excluded app's Dock and desktop history")
    }
}
