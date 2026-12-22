import Foundation

// Simulate an app that reopens its main window during the Dock's activation.
// Time is controlled explicitly. The tests never sleep or touch other apps.
private final class ReopeningApp: DesktopWindows {
    let main = WindowKey(pid: 7, id: 10)
    let manual = WindowKey(pid: 7, id: 11)
    var minimized = Set<WindowKey>()
    var now = 0.0
    var nextReopen: TimeInterval?
    var droppedReads = 0
    var ignoredWrites = 0
    var minimizeAttempts = 0
    var pending: (() -> Void)?
    var inputChanged = false

    init() { minimized.insert(manual) }
    func elapse(_ seconds: TimeInterval) {
        now += seconds
        if let time = nextReopen, now >= time {
            minimized.remove(main)
            nextReopen = nil
        }
    }

    func snapshot(only pid: pid_t?) -> [ManagedWindow] {
        if droppedReads > 0 { droppedReads -= 1; return [] }
        return [main, manual].map { ManagedWindow(key:$0, minimized:minimized.contains($0)) }
    }

    func set(_ keys: [WindowKey], minimized: Bool) -> Set<WindowKey> {
        var changes = Set<WindowKey>()
        for key in keys {
            if minimized {
                minimizeAttempts += 1
                if ignoredWrites > 0 { ignoredWrites -= 1; continue }
                if self.minimized.insert(key).inserted { changes.insert(key) }
            } else if self.minimized.remove(key) != nil { changes.insert(key) }
        }
        return changes
    }
    func activate(_ key: WindowKey) {}

    func click(_ actions: WindowSwitch, front: Bool = true, visible: Bool = true) {
        let timing = DockTiming(wait:elapse, schedule: { [weak self] _, action in self?.pending = action },
                                unchanged: { [weak self] in self?.inputChanged == false })
        actions.dockClick(pid:7, wasFront:front, before:visible ? [10] : [], timing:timing)
    }

    func finish() {
        elapse(0.25)
        let check = pending
        pending = nil
        check?()
    }
}

@main enum DockRaceTests {
    static func main() {
        var failures = 0
        func expect(_ condition:Bool, _ message:String) {
            if !condition { failures += 1; print("FAIL",message) }
        }
        for delay in [0.008, 0.022, 0.04, 0.11, 0.16] {
            let app = ReopeningApp()
            let actions = WindowSwitch(os:app)
            var misses = 0
            for _ in 0..<7 {
                app.nextReopen = app.now + delay
                app.click(actions)
                app.finish()
                if !app.minimized.contains(app.main) { misses += 1 }
                if app.minimized.contains(app.main) {
                    app.click(actions, front:false, visible:false)
                    app.finish()
                }
                expect(app.minimized == [app.manual], "only restore our own window")
            }
            expect(misses == 0, "native reopen after \(Int(delay * 1000)) ms, \(misses)/7 misses")
        }

        do {
            let app = ReopeningApp()
            let actions = WindowSwitch(os:app)
            app.minimized.insert(app.main)
            app.click(actions)
            app.finish()
            expect(app.minimized == [app.main,app.manual], "reverse restore during a minimize")
            app.click(actions, front:false, visible:false)
            expect(app.minimized == [app.manual], "unrelated manually minimized sibling")
        }
        for mode in 0...1 {
            let app = ReopeningApp()
            let actions = WindowSwitch(os:app)
            if mode == 0 { app.droppedReads = 1 } else { app.ignoredWrites = 1 }
            app.click(actions)
            app.finish()
            expect(app.minimized.contains(app.main), "transient read or write failure \(mode)")
        }
        do {
            let app = ReopeningApp()
            let actions = WindowSwitch(os:app)
            app.click(actions)
            app.minimized.remove(app.main)
            app.inputChanged = true
            app.finish()
            expect(app.minimizeAttempts == 1 && !app.minimized.contains(app.main), "never override new input")
        }
        do {
            let app = ReopeningApp()
            let actions = WindowSwitch(os:app)
            app.click(actions)
            app.click(actions,front:false, visible:false)
            app.finish()
            expect(app.minimizeAttempts == 1 && !app.minimized.contains(app.main), "a second click cancels an old retry")
            app.click(actions,front:false)
            app.finish()
            expect(app.minimized == [app.manual], "background app is brought forward")
        }
        if failures > 0 { exit(1) }
        print("PASS Dock activation races, transient failures, retry cancellation and manual windows")
    }
}
