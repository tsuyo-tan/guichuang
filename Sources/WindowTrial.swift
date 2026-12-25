import AppKit

// Optional integration check. Only the two local test apps can participate, and
// every read/write is filtered by process. No synthesized input or global shortcut.
enum WindowTrial {
    static func run() -> Bool {
        guard AXIsProcessTrusted() else { print("AX permission unavailable"); return false }
        func fixture(_ name:String) -> NSRunningApplication? {
            let matches = NSRunningApplication.runningApplications(withBundleIdentifier:"org.guichuang.test." + name)
            guard matches.count == 1, matches[0].bundleURL?.lastPathComponent == name + ".app" else { return nil }
            return matches.first
        }
        guard let main = fixture("DockCheck") else { return false }
        if CommandLine.arguments.contains("--single") {
            return singleWindow(main.processIdentifier)
        }
        let pair = CommandLine.arguments.contains("--pair")
        guard let other = fixture("DockWitness") else {
            print("Both fixture apps must be running"); return false
        }
        let a = main.processIdentifier, b = other.processIdentifier
        let os = AXWindows(trialPIDs:[a,b])
        let actions = WindowSwitch(os:os)
        let baseline = os.snapshot(only:nil).filter { !$0.minimized }.map(\.key)
        let original = os.focusedWindow(for:a) ?? baseline.first(where:{ $0.pid == a })
        guard let first = original, baseline.contains(first), baseline.filter({$0.pid == a}).count == (pair ? 1 : 2),
              baseline.filter({$0.pid == b}).count == 1 else {
            print("Unexpected fixture window count"); return false
        }
        func visible() -> Set<WindowKey> { Set(os.snapshot(only:nil).filter { !$0.minimized }.map(\.key)) }
        func pause() { Thread.sleep(forTimeInterval:0.75) }
        let initial = Set(baseline)
        let mainIDs = baseline.filter { $0.pid == a }.map(\.id)
        let otherKeys = initial.filter { $0.pid == b }
        actions.toggleDesktop(frontmost:a)
        pause()
        let didMinimize = visible().isEmpty && Set(actions.desktop) == initial
        print("desktop minimized:",didMinimize,"saved:",actions.desktop.count)
        print("expected first", first.id)
        actions.toggleDesktop(frontmost:a)
        pause()
        let didRestore = initial == visible()
        let focus = NSWorkspace.shared.frontmostApplication?.processIdentifier == a && os.focusedWindow(for:a) == first
        print("desktop restored:",didRestore,"original key window:",focus)
        if pair { return didMinimize && didRestore && focus }
        guard didRestore else { return false }
        actions.dockClick(pid:a,wasFront:true,before:mainIDs)
        pause()
        let didMinimizeGroup = visible() == otherKeys
        actions.dockClick(pid:a,wasFront:false,before:[])
        pause()
        let didRestoreGroup = visible() == initial
        print("group minimized:",didMinimizeGroup,"group restored:",didRestoreGroup)
        guard didMinimize && didRestore && focus && didMinimizeGroup && didRestoreGroup else { return false }
        // Force the same fixture to reopen before verification, without synthesizing a click.
        var check: (() -> Void)?
        let timing = DockTiming(wait: { Thread.sleep(forTimeInterval:$0) },
                                schedule: { _, action in check = action }, unchanged: { true })
        let others = initial.subtracting([first])
        let siblingIDs = mainIDs.filter { $0 != first.id }
        actions.dockClick(pid:a,wasFront:true,before:[first.id] + siblingIDs,frontOnly:true,timing:timing)
        pause()
        guard visible() == others, let check, os.set([first],minimized:false) == [first] else { return false }
        pause()
        guard visible() == initial else { return false }
        check()
        pause()
        let recovered = visible() == others
        actions.dockClick(pid:a,wasFront:true,before:siblingIDs,frontOnly:true)
        pause()
        let normalRestore = visible() == initial
        print("late reopen corrected:",recovered,"next click restored:",normalRestore)
        guard recovered && normalRestore else { return false }

        // Reopen just A without the Dock handler. The next press must minimize A
        // and leave both the hidden sibling and the other process untouched.
        actions.toggleDesktop(frontmost:a)
        pause()
        guard visible().isEmpty, os.set([first],minimized:false) == [first] else { return false }
        pause()
        guard visible() == [first] else { return false }
        actions.toggleDesktop(frontmost:a)
        pause()
        let clean = visible().isEmpty && actions.desktop == [first]
        actions.toggleDesktop(frontmost:a)
        pause()
        let direct = visible() == [first] && actions.desktop.isEmpty
        print("manual reopen then desktop:",clean,"only new group restored:",direct)
        return clean && direct
    }

    private static func singleWindow(_ pid: pid_t) -> Bool {
        let os = AXWindows(trialPIDs:[pid])
        let actions = WindowSwitch(os:os)
        guard let original = os.focusedWindow(for:pid) else { return false }
        func focused() -> Bool {
            NSWorkspace.shared.frontmostApplication?.processIdentifier == pid &&
                os.focusedWindow(for:pid) == original
        }
        for index in 1...3 {
            guard focused() else { return false }
            actions.toggleDesktop(frontmost:pid)
            Thread.sleep(forTimeInterval:0.35)
            guard actions.desktop == [original], os.snapshot(only:nil).isEmpty else { return false }
            actions.toggleDesktop(frontmost:pid)
            Thread.sleep(forTimeInterval:0.55)
            guard actions.desktop.isEmpty, focused(),
                  os.snapshot(only:nil).map(\.key) == [original] else { return false }
            print("single-window round",index,"restored and focused")
        }
        return true
    }
}
