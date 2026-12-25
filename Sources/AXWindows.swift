// Adapted from oidd/DockMinimize's WindowManager.swift and PrivateApis.swift,
// revision af045d2, MIT. See ../LICENSES/DockMinimize-MIT.txt.
// No window titles or images are requested.
import AppKit
import ApplicationServices

// Match AX windows to their window-server IDs so we do not touch other Spaces.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: inout CGWindowID) -> AXError

final class AXWindows: DesktopWindows {
    static let ignored = Set(["com.apple.dock", "com.apple.systemuiserver",
                              "com.apple.WindowManager", "com.apple.loginwindow", "com.dockminimize.app",
                              "org.guichuang.mac"])
    private var excluded: Set<String>
    // Serialized by WindowSwitch. Do not rely on an app enumerating minimized windows.
    private var savedElements: [WindowKey:AXUIElement] = [:]
    private let trialPIDs: Set<pid_t>?
    init(trialPIDs:Set<pid_t>? = nil, excluded:Set<String> = []) {
        self.trialPIDs = trialPIDs
        self.excluded = excluded
    }

    @discardableResult
    func updateExcluded(_ ids: Set<String>) -> Set<pid_t> {
        let added = ids.subtracting(excluded)
        excluded = ids
        return Set(added.flatMap {
            NSRunningApplication.runningApplications(withBundleIdentifier:$0).map(\.processIdentifier)
        })
    }

    func retainWindows(_ keys: Set<WindowKey>) {
        savedElements = savedElements.filter { keys.contains($0.key) }
    }

    func focusedWindow(for pid:pid_t) -> WindowKey? {
        applicationWindow(for:pid, attribute:kAXFocusedWindowAttribute)
    }

    private func applicationWindow(for pid:pid_t, attribute name:String) -> WindowKey? {
        guard eligible(pid) else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let value = attribute(app, name),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        var id: CGWindowID = 0
        guard _AXUIElementGetWindow(value as! AXUIElement, &id) == .success, id != 0 else { return nil }
        return WindowKey(pid:pid,id:id)
    }

    private func eligible(_ pid: pid_t) -> Bool {
        guard trialPIDs?.contains(pid) != false else { return false }
        guard pid != getpid(), let app = NSRunningApplication(processIdentifier:pid),
              !app.isTerminated, !app.isHidden, app.activationPolicy == .regular else { return false }
        let bundle = app.bundleIdentifier ?? ""
        return !Self.ignored.contains(bundle) && !excluded.contains(bundle)
    }

    private func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value
    }

    private func axWindowMap(for pid: pid_t) -> [CGWindowID: AXUIElement] {
        guard eligible(pid) else { return [:] }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.22)
        var result: [CGWindowID: AXUIElement] = [:]
        for (key, element) in savedElements where key.pid == pid { result[key.id] = element }
        guard let list = attribute(app, kAXWindowsAttribute) as? [AXUIElement] else { return result }
        for window in list {
            AXUIElementSetMessagingTimeout(window, 0.22)
            var id: CGWindowID = 0
            guard _AXUIElementGetWindow(window, &id) == .success, id != 0 else { continue }
            result[id] = window
        }
        return result
    }

    private func state(_ window: AXUIElement, known: Bool) -> Bool? {
        guard let minimized = attribute(window,kAXMinimizedAttribute) as? Bool,
              attribute(window, "AXFullScreen") as? Bool != true,
              attribute(window,kAXModalAttribute) as? Bool != true else { return nil }
        // On macOS 26.6 an ordinary AppKit window can become AXDialog solely
        // while minimized. Honor its recorded identity, never an unrelated dialog.
        if known && minimized { return true }
        if let kind = attribute(window,kAXSubroleAttribute) as? String,
           [kAXDialogSubrole,kAXSystemDialogSubrole,kAXFloatingWindowSubrole].contains(kind) { return nil }
        return minimized
    }

    // Use one work item per process for normal operations. A desktop restore can
    // also issue independent writes to previously validated sibling windows.
    private func parallel<Input,T>(_ inputs: [Input], work: (Input) -> [T]) -> [T] {
        let lock = NSLock()
        var results: [T] = []
        DispatchQueue.concurrentPerform(iterations:inputs.count) { i in
            let items = work(inputs[i])
            lock.lock()
            results.append(contentsOf:items)
            lock.unlock()
        }
        return results
    }

    func snapshot(only pid: pid_t?) -> [ManagedWindow] {
        guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String:Any]] else { return [] }
        var order: [WindowKey:Int] = [:]
        for (index,row) in rows.enumerated() {
            guard let owner = row[kCGWindowOwnerPID as String] as? pid_t, pid == nil || owner == pid,
                  row[kCGWindowLayer as String] as? Int == 0,
                  let id = row[kCGWindowNumber as String] as? CGWindowID,
                  (row[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { continue }
            order[WindowKey(pid:owner,id:id)] = index
        }
        let pids = pid.map { [$0] } ?? Array(Set(order.keys.map(\.pid)))
        let found: [ManagedWindow] = parallel(pids) { owner in
            self.axWindowMap(for:owner).compactMap { id, element -> ManagedWindow? in
                let key = WindowKey(pid:owner,id:id)
                guard pid != nil || order[key] != nil,
                      let minimized = self.state(element,known:self.savedElements[key] != nil),
                      minimized || order[key] != nil else { return nil }
                return ManagedWindow(key:key, minimized:minimized)
            }
        }
        return found.sorted { (order[$0.key] ?? Int.max) < (order[$1.key] ?? Int.max) }
    }

    private func apply(_ window: AXUIElement, minimized: Bool, known: Bool) -> Bool {
        guard state(window,known:known) == !minimized else { return false }
        return writeVerified(window, minimized:minimized)
    }

    private func writeVerified(_ window: AXUIElement, minimized: Bool) -> Bool {
        let key = kAXMinimizedAttribute as CFString
        // A synchronous AppKit minimize can span the entire Dock animation. A 220 ms
        // write timeout can lose a successful change from the restore set.
        AXUIElementSetMessagingTimeout(window, 1.15)
        defer { AXUIElementSetMessagingTimeout(window, 0.25) }
        let result = AXUIElementSetAttributeValue(window,key,minimized as CFTypeRef)
        if result == .success || result == .cannotComplete {
            for i in 0..<6 {
                if i > 0 { Thread.sleep(forTimeInterval:0.055) }
                guard let now = attribute(window,kAXMinimizedAttribute) as? Bool else { break }
                if now == minimized { return true }
            }
            if result == .success { return true }
            if AXUIElementSetAttributeValue(window,key,minimized as CFTypeRef) == .success { return true }
            return attribute(window,kAXMinimizedAttribute) as? Bool == minimized
        }
        // Some windows only expose the actual yellow button. Never substitute Cmd-H.
        return minimized && pressMinimize(window)
    }

    private func pressMinimize(_ window: AXUIElement) -> Bool {
        guard let button = attribute(window, kAXMinimizeButtonAttribute),
              CFGetTypeID(button) == AXUIElementGetTypeID() else { return false }
        let control = button as! AXUIElement
        guard attribute(control,kAXEnabledAttribute) as? Bool == true else { return false }
        return AXUIElementPerformAction(control,kAXPressAction as CFString) == .success
    }

    // Some apps accept AXMinimized but reopen on a Dock activation. Only a
    // verified, still-visible original target can take this alternate path.
    func retryMinimize(_ keys: [WindowKey]) -> Set<WindowKey> {
        guard let pid = keys.first?.pid else { return [] }
        let map = axWindowMap(for:pid)
        var changed = Set<WindowKey>()
        for key in keys where key.pid == pid {
            guard let window = map[key.id], state(window,known:false) == false else { continue }
            guard pressMinimize(window) || apply(window,minimized:true,known:false) else { continue }
            for i in 0..<5 {
                if i > 0 { Thread.sleep(forTimeInterval:0.035) }
                if attribute(window,kAXMinimizedAttribute) as? Bool == true {
                    savedElements[key] = window
                    changed.insert(key)
                    break
                }
            }
        }
        return changed
    }

    func set(_ keys: [WindowKey], minimized:Bool) -> Set<WindowKey> {
        let grouped = Dictionary(grouping:keys,by:\.pid)
        let changed: [(WindowKey, AXUIElement)] = parallel(Array(grouped.keys)) { pid in
            let map = self.axWindowMap(for:pid)
            return (grouped[pid] ?? []).compactMap { key -> (WindowKey, AXUIElement)? in
                guard let ax = map[key.id] else { return nil }
                let cached = self.savedElements[key]
                if self.apply(ax,minimized:minimized,known:cached != nil) { return (key, ax) }
                if !minimized, let cached, !CFEqual(cached,ax),
                   self.apply(cached,minimized:false,known:true) { return (key,cached) }
                return nil
            }
        }
        if minimized {
            for (key, window) in changed { savedElements[key] = window }
        }
        return Set(changed.map { $0.0 })
    }

    // The Dock can stack the newest animation above earlier ones. Prepare references
    // first, including siblings, so no AX read queues behind a running animation.
    func restoreStack(_ keys: [WindowKey], unchanged: () -> Bool) -> Set<WindowKey> {
        guard keys.count > 1 else { return set(keys,minimized:false) }
        let grouped = Dictionary(grouping:keys,by:\.pid)
        let candidates: [(WindowKey,AXUIElement)] = parallel(Array(grouped.keys)) { pid in
            let map = self.axWindowMap(for:pid)
            return (grouped[pid] ?? []).compactMap { key in
                guard let window = map[key.id],
                      self.state(window,known:self.savedElements[key] != nil) == true else { return nil }
                return (key, window)
            }
        }
        let prepared = Dictionary(uniqueKeysWithValues:candidates)
        let order = keys.filter { prepared[$0] != nil }
        guard let target = order.first else { return [] }
        let launch = RestoreLaunch(count:order.count)
        // Submit A in the same wave as the backgrounds. Wait only for dispatch,
        // never for the other AX replies (which can take an entire animation).
        let changed: [WindowKey] = parallel([target] + order.dropFirst().reversed()) { key in
            guard let window = prepared[key] else { return [] }
            launch.begin(isTarget:key == target)
            var used = window
            if !self.writeVerified(window,minimized:false) {
                guard let cached = self.savedElements[key], !CFEqual(cached,window),
                      self.apply(cached,minimized:false,known:true) else { return [] }
                used = cached
            }
            if key == target && unchanged() {
                self.correctFocus(key,window:used,since:ProcessInfo.processInfo.systemUptime,final:false)
            }
            return [key]
        }
        return Set(changed)
    }

    static func noInput(since start:TimeInterval) -> Bool {
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        return [CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]
            .allSatisfy { CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:$0) >= elapsed }
    }

    private func correctFocus(_ key: WindowKey, window prepared: AXUIElement? = nil, since start: TimeInterval,
                              final: Bool) {
        guard eligible(key.pid), let app = NSRunningApplication(processIdentifier:key.pid),
              Self.noInput(since:start) else { return }
        func inFront() -> Bool {
            NSWorkspace.shared.frontmostApplication?.processIdentifier == key.pid
        }
        func needsCorrection() -> Bool {
            !inFront() || key.needsFocusCorrection(
                focused:focusedWindow(for:key.pid),
                main:applicationWindow(for:key.pid,attribute:kAXMainWindowAttribute),
                final:final)
        }
        // Leave the normal handoff from Dock alone, including the window list.
        guard needsCorrection(), Self.noInput(since:start),
              let window = prepared ?? axWindowMap(for:key.pid)[key.id],
              Self.noInput(since:start) else { return }
        let appAX = AXUIElementCreateApplication(key.pid)
        AXUIElementSetMessagingTimeout(appAX,0.25)
        if !inFront() {
            DispatchQueue.main.sync {
                if Self.noInput(since:start) { _ = app.activate(options:[]) }
            }
            guard Self.noInput(since:start) else { return }
            if !inFront() {
                AXUIElementSetAttributeValue(appAX,kAXFrontmostAttribute as CFString,kCFBooleanTrue)
            }
            guard needsCorrection() else { return }
        }
        guard Self.noInput(since:start) else { return }
        AXUIElementSetAttributeValue(appAX,kAXFocusedWindowAttribute as CFString,window)
        guard needsCorrection() else { return }
        if attribute(window,kAXMainAttribute) as? Bool != true && Self.noInput(since:start) {
            AXUIElementSetAttributeValue(window,kAXMainAttribute as CFString,kCFBooleanTrue)
            guard needsCorrection() else { return }
        }
        guard Self.noInput(since:start) else { return }
        AXUIElementPerformAction(window,kAXRaiseAction as CFString)
    }

    func activate(_ key:WindowKey) {
        let start = ProcessInfo.processInfo.systemUptime
        correctFocus(key,since:start,final:false)
        // An app can finish restoring after its AX write returns.
        Thread.sleep(forTimeInterval:0.16)
        correctFocus(key,since:start,final:true)
    }
}
