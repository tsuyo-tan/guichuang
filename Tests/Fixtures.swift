import AppKit

// Signed as two different lightweight applications by trial.sh. Observe only our
// own notifications so the test fixture never needs Accessibility permission.
let app = NSApplication.shared
let witness = Bundle.main.bundleIdentifier == "org.guichuang.test.DockWitness"
app.setActivationPolicy(.regular)
let screen = NSScreen.main!.visibleFrame
let windows = (0..<(witness ? 1 : 3)).map { index -> NSWindow in
    let frame = NSRect(x:screen.midX + (witness ? 20 : -370) + CGFloat(index*20),
                       y:screen.midY + CGFloat(index*35),width:320,height:106)
    let window = NSWindow(contentRect:frame,styleMask:[.titled,.miniaturizable,.closable],
                          backing:.buffered,defer:false)
    window.title = witness ? "对照窗口" : "窗口恢复测试 · \(index + 1)"
    let label = NSTextField(labelWithString:"正在验证窗口切换，完成后将自动关闭")
    label.frame = NSRect(x:24,y:42,width:284,height:22)
    window.contentView?.addSubview(label)
    window.isReleasedWhenClosed = false
    for (event,description) in [(NSWindow.didMiniaturizeNotification,"min"),
                                (NSWindow.didDeminiaturizeNotification,"restore")] {
        _ = NotificationCenter.default.addObserver(forName:event, object:window, queue:.main) { _ in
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
    if !witness { windows[2].miniaturize(nil) }
    windows[0].makeKeyAndOrderFront(nil)
    app.activate(ignoringOtherApps:true)
}
let timer = Timer.scheduledTimer(withTimeInterval:0.25,repeats:true) { _ in
    if FileManager.default.fileExists(atPath:stop) { app.terminate(nil) }
}
DispatchQueue.main.asyncAfter(deadline:.now()+36) { app.terminate(nil) }
app.run()
