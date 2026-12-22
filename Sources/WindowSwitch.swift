// Derived from DockMinimize 1.0.8's WindowManager snapshot logic. See ../LICENSE.
import Foundation

struct WindowKey: Hashable {
    let pid: pid_t
    let id: UInt32
}

struct ManagedWindow {
    let key: WindowKey
    var minimized: Bool
}

protocol DesktopWindows {
    // Ordered front to back. For a Dock click also include minimized windows.
    func snapshot(only pid: pid_t?) -> [ManagedWindow]
    func set(_ keys: [WindowKey], minimized: Bool) -> Set<WindowKey>
    func activate(_ key: WindowKey)
    func focusedWindow(for pid: pid_t) -> WindowKey?
    func retainWindows(_ keys: Set<WindowKey>)
    // Return the running processes whose saved windows should be forgotten.
    func updateExcluded(_ ids: Set<String>) -> Set<pid_t>
}

extension DesktopWindows {
    func focusedWindow(for pid: pid_t) -> WindowKey? { nil }
    func retainWindows(_ keys: Set<WindowKey>) {}
    func updateExcluded(_ ids: Set<String>) -> Set<pid_t> { [] }
}

// All recognized actions are serialized off the event tap.
final class WindowSwitch {
    let os: DesktopWindows
    private(set) var desktop: [WindowKey] = []
    private var dock: [pid_t: [WindowKey]] = [:]

    init(os: DesktopWindows) { self.os = os }
    private func prune() {
        os.retainWindows(Set(desktop + dock.values.flatMap { $0 }))
    }

    func clearForNewSpace() {
        desktop.removeAll()
        dock.removeAll()
        prune()
    }
    func forget(pid: pid_t) {
        dock[pid] = nil
        desktop.removeAll { $0.pid == pid }
        prune()
    }

    func updateExcluded(_ ids: Set<String>) {
        let removed = os.updateExcluded(ids)
        guard !removed.isEmpty else { return }
        for pid in removed { dock[pid] = nil }
        desktop.removeAll { removed.contains($0.pid) }
        prune()
    }

    func toggleDesktop(frontmost: pid_t? = nil, refocus: Bool = true) {
        defer { prune() }
        if !desktop.isEmpty, restoreDesktop(refocus:refocus) { return }
        let focused = frontmost.flatMap { os.focusedWindow(for:$0) }
        var visible = os.snapshot(only:nil).filter { !$0.minimized }.map(\.key)
        // An overlay can lead the window list while the user types in another app.
        if let pid = frontmost,
           let index = visible.firstIndex(where:{ $0 == focused }) ?? visible.firstIndex(where:{ $0.pid == pid }) {
            let target = visible.remove(at:index)
            visible.insert(target,at:0)
        }
        let changed = os.set(visible, minimized:true)
        desktop = visible.filter { changed.contains($0) }
    }

    @discardableResult
    func restoreDesktop(refocus: Bool = true) -> Bool {
        defer { prune() }
        let saved = desktop
        guard let target = saved.first else { return false }
        var restored: Set<WindowKey>
        if refocus {
            // Restoring different apps is concurrent. Give the original key window
            // its own last batch so no other app's unminimize begins after it.
            restored = os.set(saved.dropFirst().reversed(), minimized:false)
            restored.formUnion(os.set([target], minimized:false))
        } else {
            restored = os.set(saved.reversed(), minimized:false)
        }
        let pending = Dictionary(grouping:saved.filter { !restored.contains($0) }, by:\.pid)
        let stillMinimized = Set(pending.keys.flatMap { os.snapshot(only:$0).filter(\.minimized).map(\.key) })
        desktop = saved.filter(stillMinimized.contains)
        if refocus, let first = saved.first(where:restored.contains) { os.activate(first) }
        // All saved windows were reopened manually or closed. Treat this press as a new cycle.
        return !restored.isEmpty || !desktop.isEmpty
    }

    func dockClick(pid: pid_t, wasFront: Bool, before: [UInt32], frontOnly: Bool = false) {
        defer { prune() }
        let windows = os.snapshot(only:pid)
        guard !windows.isEmpty else { return } // Normal Dock launch or reopen.
        let current = Set(windows.map(\.key))
        let prior = before.map { WindowKey(pid:pid,id:$0) }.filter(current.contains)
        let visible = windows.filter { !$0.minimized }.map(\.key)
        let minimized = windows.filter(\.minimized).map(\.key)
        let fromDesktop = desktop.filter { $0.pid == pid && current.contains($0) }
        let group = (dock[pid] ?? []).filter(current.contains)

        // The app may remain frontmost with visible siblings. Check both snapshots:
        // a rapid second press can precede the minimize, or the Dock can reopen a
        // window between press and release. Neither should minimize its sibling.
        let returning = frontOnly && group.contains { minimized.contains($0) || !prior.contains($0) }
        if wasFront && !prior.isEmpty && !visible.isEmpty && !returning {
            let targets = frontOnly ? Array(prior.prefix(1)) : prior
            let changed = os.set(targets, minimized:true)
            if !changed.isEmpty {
                dock[pid] = targets.filter(changed.contains)
                desktop.removeAll { $0.pid == pid }
            }
            return
        }

        let targets: [WindowKey]
        if !fromDesktop.isEmpty { targets = fromDesktop }
        else if !group.isEmpty { targets = group }
        else if visible.isEmpty { targets = frontOnly ? Array(minimized.prefix(1)) : minimized }
        else { return } // Native Dock already brings a visible background app forward.
        let restored = os.set(targets.reversed(), minimized:false)
        if let first = targets.first(where:restored.contains) { os.activate(first) }
        let failed = targets.filter { minimized.contains($0) && !restored.contains($0) }
        // A desktop action can have minimized the remaining siblings of an
        // earlier Dock action. Preserve that separate group for its own click.
        if fromDesktop.isEmpty { dock[pid] = failed.isEmpty ? nil : failed }
        desktop.removeAll { $0.pid == pid && !failed.contains($0) }
    }
}
