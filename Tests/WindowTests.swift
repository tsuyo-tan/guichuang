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
        do {
            let target = WindowKey(pid:50,id:101), sibling = WindowKey(pid:50,id:102)
            func shouldCorrect(_ focus: WindowKey?, _ main: WindowKey?, final: Bool) -> Bool {
                target.needsFocusCorrection(focused:focus, main:main, final:final)
            }
            for final in [false,true] {
                precondition(!shouldCorrect(target,nil,final:final))
                precondition(!shouldCorrect(nil,target,final:final))
                precondition(shouldCorrect(sibling,target,final:final))
                precondition(shouldCorrect(sibling,nil,final:final))
            }
            precondition(!shouldCorrect(nil,nil,final:false))
            precondition(shouldCorrect(nil,sibling,final:true))
            precondition(shouldCorrect(nil,nil,final:true))
            print("PASS transient missing focus does not trigger a raise, genuine focus loss is corrected")
        }
        do {
            // The target must start while both peers are still animating.
            let launch = RestoreLaunch(count:3)
            let dispatched = DispatchGroup()
            let finish = DispatchSemaphore(value:0)
            let workers = DispatchGroup()
            for _ in 0..<2 {
                dispatched.enter()
                DispatchQueue.global(qos:.userInitiated).async(group:workers) {
                    launch.begin(isTarget:false)
                    dispatched.leave()
                    _ = finish.wait(timeout:.now() + 1)
                }
            }
            launch.begin(isTarget:true)
            precondition(dispatched.wait(timeout:.now()) == .success)
            precondition(workers.wait(timeout:.now()) == .timedOut)
            finish.signal()
            finish.signal()
            precondition(workers.wait(timeout:.now() + 1) == .success)
            let late = RestoreLaunch(count:2)
            let start = ProcessInfo.processInfo.systemUptime
            late.begin(isTarget:true)
            precondition(ProcessInfo.processInfo.systemUptime - start < 0.2)
            late.begin(isTarget:false)
            print("PASS one restore wave without waiting for background animations or a missing peer")
        }
        for source in ["Dock", "manual", "new", "same app"] {
            let os = Model()
            let actions = WindowSwitch(os:os)
            os.load([(50,101,false),(60,201,false),(60,202,true)])
            actions.toggleDesktop(frontmost:50)
            switch source {
            case "Dock": actions.dockClick(pid:50, wasFront:false, before:[])
            case "manual": os.items[0].minimized = false
            case "new": os.items.append(ManagedWindow(key:.init(pid:70,id:301),minimized:false))
            default: os.items.append(ManagedWindow(key:.init(pid:60,id:203),minimized:false))
            }
            let active = os.items.first { !$0.minimized }!.key
            os.requests.removeAll()
            actions.toggleDesktop(frontmost:active.pid)
            guard os.requests.count == 1, os.requests.first?.0 == active, os.requests.first?.1 == true,
                  os.flags.allSatisfy({ $0 }), actions.desktop == [active], os.retained == [active] else {
                print("FAIL a visible window must minimize without restoring an older group:", source)
                exit(1)
            }
            actions.toggleDesktop(frontmost:active.pid)
            precondition(os.items.filter { !$0.minimized }.map(\.key) == [active])
            precondition(actions.desktop.isEmpty && os.retained.isEmpty)
        }
        print("PASS visible windows supersede stale desktop groups after Dock, manual and new-window opens")
        do {
            let os = Model()
            let actions = WindowSwitch(os:os)
            os.load([(50,101,false),(60,201,false)])
            actions.toggleDesktop(panel:.front)
            os.items[0].minimized = false
            var panel: WindowSwitch.PanelPosition?
            actions.toggleDesktop(frontmost:50, restorePanel:{ panel = $0 })
            precondition(panel == nil && os.flags == [true,true])
            actions.toggleDesktop(restorePanel:{ panel = $0 })
            precondition(panel == nil && os.flags == [false,true])
            actions.toggleDesktop()
            actions.toggleDesktop(panel:.front, restorePanel:{ panel = $0 })
            precondition(panel == nil && os.flags == [true,true])
            actions.toggleDesktop(restorePanel:{ panel = $0 })
            precondition(panel == .front && os.flags == [true,true])
            actions.toggleDesktop(panel:.front)
            actions.clearForNewSpace()
            actions.toggleDesktop(restorePanel:{ _ in preconditionFailure("restored a panel from a different Space") })
            os.load([(50,101,false)])
            actions.toggleDesktop(panel:.front)
            actions.toggleDesktop(restorePanel:{ position in precondition(position == .front && os.flags == [true]) })
            precondition(os.flags == [false])
            print("PASS settings panel follows current visibility and resets on a new Space")
        }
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
        actions.toggleDesktop()
        guard os.flags == [false,false,true] else {
            print("FAIL a window refusing to minimize must not strand the previous group")
            exit(1)
        }
        actions.toggleDesktop()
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
        // An explicit retry is distinct from pressing the desktop shortcut with a visible window.
        precondition(actions.restoreDesktop())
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
        os.batches.removeAll()
        actions.toggleDesktop(frontmost:60)
        precondition(os.flags == [false,false,false,true] && os.activated == os.focused)
        guard os.batches.count == 1, os.batches.first?.last == os.focused else {
            print("FAIL restore must put the focused window on top in one batch",os.batches.map { $0.map(\.id) })
            exit(1)
        }
        os.focused = .init(pid:50,id:999)
        actions.toggleDesktop(frontmost:50)
        actions.toggleDesktop()
        precondition(os.activated == os.items[1].key)
        print("PASS focused window tops a single batch, independent of layer order")

        os.activated = nil
        actions.toggleDesktop(frontmost:50)
        actions.toggleDesktop(unchanged: { false })
        precondition(os.flags == [false,false,false,true] && os.activated == nil)
        print("PASS new user input cancels foreground correction")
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
        precondition(os.flags == [true,true,true,true] && actions.desktop.map(\.id) == [101,102])
        actions.toggleDesktop()
        precondition(os.flags == [false,false,true,true] && os.retained.isEmpty)
        actions.dockClick(pid:60, wasFront:false, before:[])
        precondition(os.flags == [false,false,true,false])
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
