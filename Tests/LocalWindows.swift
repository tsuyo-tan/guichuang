#if SELF_TEST
import AppKit

// Exercise the production state machine using three real, local AppKit windows.
// This fixture cannot touch other processes and does not test cross-process AX.
private final class LocalWindowsAPI: DesktopWindows {
    let windows:[NSWindow]
    var restores: [UInt32] = []
    init(_ windows:[NSWindow]) { self.windows = windows }
    func snapshot(only pid:pid_t?) -> [ManagedWindow] {
        DispatchQueue.main.sync {
            windows.compactMap { window -> ManagedWindow? in
                guard pid != nil || !window.isMiniaturized else { return nil }
                return ManagedWindow(key:WindowKey(pid:getpid(),id:UInt32(window.windowNumber)),
                                     minimized:window.isMiniaturized)
            }
        }
    }
    func set(_ keys:[WindowKey],minimized:Bool) -> Set<WindowKey> {
        DispatchQueue.main.sync {
            Set(keys.filter { key in
                guard let window = windows.first(where:{$0.windowNumber == Int(key.id)}),
                      window.isMiniaturized != minimized else { return false }
                if minimized { window.miniaturize(nil) } else {
                    restores.append(key.id)
                    window.deminiaturize(nil)
                }
                return true
            })
        }
    }
    func activate(_ key:WindowKey) {}
}

@main enum LocalWindows {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let windows = (0..<3).map { i -> NSWindow in
            let rect = NSRect(x:32+i*28,y:170+i*28,width:316,height:136)
            let view = NSWindow(contentRect:rect, styleMask:[.titled,.miniaturizable,.closable], backing:.buffered, defer:false)
            view.title = "归窗 · 测试窗口 " + String(i+1)
            view.animationBehavior = .none
            view.orderFront(nil)
            return view
        }
        let ids = windows.prefix(2).map { UInt32($0.windowNumber) }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.3) {
            windows[2].miniaturize(nil)
            DispatchQueue.global(qos:.userInitiated).async {
                let api = LocalWindowsAPI(windows)
                let actions = WindowSwitch(os:api)
                func expect(_ flags:[Bool], _ status:String) {
                    for _ in 0..<40 {
                        Thread.sleep(forTimeInterval:0.05)
                        if DispatchQueue.main.sync(execute:{windows.map(\.isMiniaturized) == flags}) {
                            print("PASS",status)
                            Thread.sleep(forTimeInterval:0.35)
                            return
                        }
                    }
                    print("FAIL",status,"flags:",DispatchQueue.main.sync { windows.map(\.isMiniaturized) })
                    exit(1)
                }
                expect([false,false,true],"one manually minimized")
                let initial = api.snapshot(only:nil)
                guard initial.count == 2, initial.allSatisfy({ $0.key.pid == getpid() && ids.contains($0.key.id) }) else {
                    print("FAIL normal visible count",initial.count); exit(1)
                }
                actions.toggleDesktop()
                expect([true,true,true],"AppKit minimize two actual windows")
                actions.toggleDesktop()
                expect([false,false,true],"AppKit restore only this batch")
                precondition(api.restores == Array(ids.reversed()))
                actions.toggleDesktop()
                expect([true,true,true],"AppKit second cycle")
                DispatchQueue.main.sync { windows[1].deminiaturize(nil) }
                expect([true,false,true],"one reopened outside the shortcut")
                actions.toggleDesktop()
                expect([true,true,true],"one press minimizes, no stale restore")
                actions.toggleDesktop()
                expect([true,false,true],"only the newest window returns")
                precondition(api.restores == Array(ids.reversed()) + [ids[1]])
                DispatchQueue.main.sync { windows[0].deminiaturize(nil) }
                expect([false,false,true],"prepare next Dock check")
                actions.dockClick(pid:getpid(),wasFront:true,before:ids)
                expect([true,true,true],"Dock decision with AppKit windows")
                actions.dockClick(pid:getpid(),wasFront:true,before:[])
                expect([false,false,true],"Dock restore leaves third window minimized")
                var recheck: (() -> Void)?
                let timing = DockTiming(wait: { Thread.sleep(forTimeInterval:$0) },
                                        schedule: { _, task in recheck = task }, unchanged: { true })
                actions.dockClick(pid:getpid(),wasFront:true,before:ids,frontOnly:true,timing:timing)
                expect([true,false,true],"only the original front window minimizes")
                DispatchQueue.main.sync { windows[0].deminiaturize(nil) }
                expect([false,false,true],"fixture forces a late native reopen")
                recheck?()
                expect([true,false,true],"one verification re-minimizes the same window")
                actions.dockClick(pid:getpid(),wasFront:true,before:[ids[1]],frontOnly:true)
                expect([false,false,true],"next click restores normally")
                DispatchQueue.main.async {
                    windows.forEach { $0.orderOut(nil) }
                    exit(0)
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+25) { print("FAIL test timeout"); exit(1) }
        app.run()
    }
}
#endif
