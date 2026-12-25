import AppKit

// Signed as two different lightweight applications by trial.sh. Observe only our
// own notifications so the test fixture never needs Accessibility permission.
let single = CommandLine.arguments.contains("--single")
let pair = CommandLine.arguments.contains("--pair")
// In the single-window trial the window is already key, but its AX owner
// doesn't report the focused window until the first redraw has settled.
private var restoredAt: TimeInterval?
final class TrialApp: NSApplication {
    override func accessibilityFocusedWindow() -> Any? {
        if single, let restoredAt, ProcessInfo.processInfo.systemUptime - restoredAt < 0.12 {
            if isActive && keyWindow != nil {
                FileHandle.standardOutput.write(Data("delayed focus while key\n".utf8))
            }
            return nil
        }
        return super.accessibilityFocusedWindow()
    }
    override func setAccessibilityFocusedWindow(_ value: Any?) {
        if single { FileHandle.standardOutput.write(Data("focus write\n".utf8)) }
        super.setAccessibilityFocusedWindow(value)
    }
}
final class TrialWindow: NSWindow {
    override func setAccessibilityMain(_ value: Bool) {
        if single { FileHandle.standardOutput.write(Data("main write\n".utf8)) }
        super.setAccessibilityMain(value)
    }
    override func accessibilityPerformRaise() -> Bool {
        if single { FileHandle.standardOutput.write(Data("raise write\n".utf8)) }
        return super.accessibilityPerformRaise()
    }
}
let app = TrialApp.shared
let witness = Bundle.main.bundleIdentifier == "org.guichuang.test.DockWitness"
app.setActivationPolicy(.regular)
let screen = NSScreen.main!.visibleFrame
let windows = (0..<(witness || single || pair ? 1 : 3)).map { index -> NSWindow in
    let frame = NSRect(x:screen.maxX - 410 + (witness ? 36 : 0) + CGFloat(index*18),
                       y:screen.minY + 125 + CGFloat(index*20),width:320,height:106)
    let window = TrialWindow(contentRect:frame,styleMask:[.titled,.miniaturizable,.closable],
                          backing:.buffered,defer:false)
    window.title = witness ? "对照窗口" : "窗口恢复测试 · \(index + 1)"
    let label = NSTextField(labelWithString:"正在验证窗口切换，完成后将自动关闭")
    label.frame = NSRect(x:24,y:42,width:284,height:22)
    window.contentView?.addSubview(label)
    window.isReleasedWhenClosed = false
    for (event,description) in [(NSWindow.didMiniaturizeNotification,"min"),
                                (NSWindow.didDeminiaturizeNotification,"restore")] {
        _ = NotificationCenter.default.addObserver(forName:event, object:window, queue:.main) { _ in
            if event == NSWindow.didDeminiaturizeNotification {
                restoredAt = ProcessInfo.processInfo.systemUptime
                let stamp = DispatchTime.now().uptimeNanoseconds
                FileHandle.standardOutput.write(Data("restoredAt \(stamp) \(window.windowNumber)\n".utf8))
            }
            FileHandle.standardOutput.write(Data("\(description) \(index + 1)\n".utf8))
        }
    }
    window.orderFront(nil)
    return window
}
_ = NotificationCenter.default.addObserver(forName:NSApplication.didHideNotification,object:app,queue:.main) { _ in
    FileHandle.standardOutput.write(Data("hidden\n".utf8))
}
let stop = CommandLine.arguments.last!
DispatchQueue.main.asyncAfter(deadline:.now()+0.15) {
    if windows.count == 3 { windows[2].miniaturize(nil) }
    windows[0].makeKeyAndOrderFront(nil)
    app.activate(ignoringOtherApps:true)
    FileHandle.standardOutput.write(Data("ready\n".utf8))
}
let timer = Timer.scheduledTimer(withTimeInterval:0.25,repeats:true) { _ in
    if FileManager.default.fileExists(atPath:stop) { app.terminate(nil) }
}
DispatchQueue.main.asyncAfter(deadline:.now()+36) { app.terminate(nil) }

// Observe only these two fixtures, including during synchronous AppKit calls.
// Compare actual window-server order with the per-window completion timestamps.
if !witness && !single, let other = NSRunningApplication.runningApplications(
    withBundleIdentifier:"org.guichuang.test.DockWitness").first {
    let owners: Set<pid_t> = [getpid(), other.processIdentifier]
    let target = UInt32(windows[0].windowNumber)
    let expected = pair ? 2 : 3
    DispatchQueue.global(qos:.userInitiated).async {
        var clear = false
        var order: [UInt32] = []
        var timestamps: [Int] = []
        var start: TimeInterval?
        var seen = Set<UInt32>()
        var fullAt: TimeInterval?
        let deadline = ProcessInfo.processInfo.systemUptime + 12
        while ProcessInfo.processInfo.systemUptime < deadline {
            Thread.sleep(forTimeInterval:0.008)
            guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                                        kCGNullWindowID) as? [[String:Any]] else { continue }
            let visible: [UInt32] = rows.compactMap { row in
                guard let pid = row[kCGWindowOwnerPID as String] as? pid_t, owners.contains(pid),
                      row[kCGWindowLayer as String] as? Int == 0,
                      (row[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { return nil }
                return row[kCGWindowNumber as String] as? UInt32
            }
            if visible.isEmpty { clear = true }
            guard clear, let top = visible.first else { continue }
            let now = ProcessInfo.processInfo.systemUptime
            if start == nil { start = now }
            if order.last != top {
                order.append(top)
                timestamps.append(Int((now - start!) * 1000))
            }
            seen.formUnion(visible)
            if fullAt == nil && visible.count == expected { fullAt = now }
            if let fullAt, now - fullAt > 0.45 {
                // Allow a short launch skew while other windows are still tiny.
                // Once A is in front, any observed cover (even A, B, A) fails.
                let first = order.firstIndex(of:target)
                let held = first != nil && first == order.count - 1
                let prompt = first.map { timestamps[$0] <= 35 } ?? false
                let result = held && prompt && seen.count == expected ? "PASS" : "FAIL"
                let line = "\(result) window order \(order) at ms \(timestamps), original \(target)\n"
                FileHandle.standardOutput.write(Data(line.utf8))
                break
            }
        }
    }
}

app.run()
