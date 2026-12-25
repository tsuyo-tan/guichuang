// Derived from DockMinimize 1.0.8's WindowManager snapshot logic.
// Upstream MIT notice in ../LICENSES/DockMinimize-MIT.txt.
import Foundation

struct WindowKey: Hashable {
    let pid: pid_t
    let id: UInt32

    // Only used when this app is already in front. Some apps temporarily report
    // no focused window as the Dock animation hands off to the real window.
    func needsFocusCorrection(focused: WindowKey?, main: @autoclosure () -> WindowKey?,
                              final: Bool) -> Bool {
        if let focused { return focused != self }
        return final && main() != self
    }
}

struct ManagedWindow {
    let key: WindowKey
    var minimized: Bool
}

protocol DesktopWindows {
    // Ordered front to back. For a Dock click also include minimized windows.
    func snapshot(only pid: pid_t?) -> [ManagedWindow]
    func set(_ keys: [WindowKey], minimized: Bool) -> Set<WindowKey>
    // Keys arrive in front-to-back order. Keep the front window above the
    // others throughout the animation, even when one app owns multiple windows.
    func restoreStack(_ keys: [WindowKey], unchanged: () -> Bool) -> Set<WindowKey>
    func retryMinimize(_ keys: [WindowKey]) -> Set<WindowKey>
    func activate(_ key: WindowKey)
    func focusedWindow(for pid: pid_t) -> WindowKey?
    func retainWindows(_ keys: Set<WindowKey>)
    // Return the running processes whose saved windows should be forgotten.
    func updateExcluded(_ ids: Set<String>) -> Set<pid_t>
}

extension DesktopWindows {
    func restoreStack(_ keys: [WindowKey], unchanged: () -> Bool) -> Set<WindowKey> {
        set(keys.reversed(), minimized:false)
    }
    func retryMinimize(_ keys: [WindowKey]) -> Set<WindowKey> { set(keys, minimized:true) }
    func focusedWindow(for pid: pid_t) -> WindowKey? { nil }
    func retainWindows(_ keys: Set<WindowKey>) {}
    func updateExcluded(_ ids: Set<String>) -> Set<pid_t> { [] }
}

// One caller per prepared window on the window worker pool. Slow peers must
// never hold the key window until the Dock animation completes.
final class RestoreLaunch {
    private let background = DispatchGroup()
    private let hasPeers: Bool

    init(count:Int) {
        hasPeers = count > 1
        if hasPeers { for _ in 1..<count { background.enter() } }
    }

    func begin(isTarget: Bool) {
        guard hasPeers else { return }
        guard isTarget else { background.leave(); return }
        _ = background.wait(timeout:.now() + .milliseconds(20))
        // A small offset lets Dock place A above the already starting animations.
        Thread.sleep(forTimeInterval:0.008)
    }
}

// The native Dock receives the same mouse-up. Let its reopen request go first.
// Schedule the single follow-up on the same window queue, without blocking it.
struct DockTiming {
    let wait: (TimeInterval) -> Void
    let schedule: (TimeInterval, @escaping () -> Void) -> Void
    let unchanged: () -> Bool
}

// All recognized actions are serialized off the event tap.
final class WindowSwitch {
    let os: DesktopWindows
    private(set) var desktop: [WindowKey] = []
    // Our settings window is hidden by AppKit and is absent from the AX snapshot.
    enum PanelPosition { case front, back }
    private var savedPanel: PanelPosition?
    // Windows that remained onscreen after the last minimize cannot block its undo.
    private var refused = Set<WindowKey>()
    private var dock: [pid_t: [WindowKey]] = [:]
    private var revision: UInt64 = 0

    init(os: DesktopWindows) { self.os = os }
    private func prune() {
        os.retainWindows(Set(desktop + dock.values.flatMap { $0 }))
    }

    func forgetPanel() { savedPanel = nil }

    func clearForNewSpace() {
        revision &+= 1
        desktop.removeAll()
        savedPanel = nil
        refused.removeAll()
        dock.removeAll()
        prune()
    }
    func forget(pid: pid_t) {
        revision &+= 1
        dock[pid] = nil
        refused = refused.filter { $0.pid != pid }
        desktop.removeAll { $0.pid == pid }
        prune()
    }

    func updateExcluded(_ ids: Set<String>) {
        revision &+= 1
        let removed = os.updateExcluded(ids)
        guard !removed.isEmpty else { return }
        for pid in removed { dock[pid] = nil }
        refused = refused.filter { !removed.contains($0.pid) }
        desktop.removeAll { removed.contains($0.pid) }
        prune()
    }

    func toggleDesktop(frontmost: pid_t? = nil, refocus: Bool = true,
                       panel: PanelPosition? = nil, unchanged: () -> Bool = { true },
                       restorePanel: (PanelPosition) -> Void = { _ in }) {
        revision &+= 1
        defer { prune() }
        // A Dock click, a manual reopen or a new window can interrupt a desktop
        // cycle. Only a clear desktop is a request to restore the previous group.
        var visible = os.snapshot(only:nil).filter { !$0.minimized }.map(\.key)
        let hasGroup = !desktop.isEmpty || savedPanel != nil
        if panel == nil && (visible.isEmpty || (hasGroup && visible.allSatisfy(refused.contains))) {
            let previous = savedPanel
            savedPanel = nil
            let panelFirst = previous == .front && refocus
            if panelFirst { restorePanel(unchanged() ? .front : .back) }
            restoreDesktop(refocus:refocus && !panelFirst, unchanged:unchanged)
            if previous != nil && !panelFirst { restorePanel(.back) }
            return
        }
        savedPanel = panel
        let focused = frontmost.flatMap { os.focusedWindow(for:$0) }
        // An overlay can lead the window list while the user types in another app.
        if let pid = frontmost,
           let index = visible.firstIndex(where:{ $0 == focused }) ?? visible.firstIndex(where:{ $0.pid == pid }) {
            let target = visible.remove(at:index)
            visible.insert(target,at:0)
        }
        let changed = os.set(visible, minimized:true)
        desktop = visible.filter { changed.contains($0) }
        refused = Set(visible).subtracting(changed)
    }

    @discardableResult
    func restoreDesktop(refocus: Bool = true, unchanged: () -> Bool = { true }) -> Bool {
        revision &+= 1
        defer { prune() }
        let saved = desktop
        guard !saved.isEmpty else { return false }
        let restored = refocus
            ? os.restoreStack(saved, unchanged:unchanged)
            : os.set(saved.reversed(), minimized:false)
        if refocus, let first = saved.first(where:restored.contains), unchanged() { os.activate(first) }
        let pending = Dictionary(grouping:saved.filter { !restored.contains($0) }, by:\.pid)
        let stillMinimized = Set(pending.keys.flatMap { os.snapshot(only:$0).filter(\.minimized).map(\.key) })
        desktop = saved.filter(stillMinimized.contains)
        return !restored.isEmpty || !desktop.isEmpty
    }

    func dockClick(pid: pid_t, wasFront: Bool, before: [UInt32], frontOnly: Bool = false,
                   timing: DockTiming? = nil) {
        revision &+= 1
        defer { prune() }
        let mayMinimize = wasFront && !before.isEmpty
        if mayMinimize { timing?.wait(0.055) }
        var windows = os.snapshot(only:pid)
        if mayMinimize, !windows.contains(where: { before.contains($0.key.id) }),
           let timing, timing.unchanged() {
            timing.wait(0.035)
            windows = os.snapshot(only:pid)
        }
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
        if wasFront && !prior.isEmpty && !returning &&
            (!visible.isEmpty || (group.isEmpty && fromDesktop.isEmpty)) {
            let targets = frontOnly ? Array(prior.prefix(1)) : prior
            // A window visible at mouse-down can already be minimized at mouse-up.
            // Never turn that press into a restore of unrelated, older windows.
            let alreadyDown = Set(targets.filter(minimized.contains))
            let changed = os.set(targets.filter(visible.contains), minimized:true).union(alreadyDown)
            recordMinimize(pid:pid, targets:targets, changed:changed)
            if let timing {
                let issued = revision
                timing.schedule(0.14) { [weak self] in
                    guard let self, self.revision == issued, timing.unchanged() else { return }
                    let visibleNow = Set(self.os.snapshot(only:pid).filter { !$0.minimized }.map(\.key))
                    let bounced = targets.filter(visibleNow.contains)
                    guard !bounced.isEmpty, timing.unchanged() else { return }
                    let verified = changed.subtracting(bounced).union(self.os.retryMinimize(bounced))
                    self.dock[pid] = nil
                    self.recordMinimize(pid:pid, targets:targets, changed:verified)
                    self.prune()
                }
            }
            return
        }
        if wasFront && !before.isEmpty && prior.isEmpty && group.isEmpty && fromDesktop.isEmpty {
            return // No known window from this press. Never restore a different window.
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

    private func recordMinimize(pid: pid_t, targets: [WindowKey], changed: Set<WindowKey>) {
        guard !changed.isEmpty else { return }
        refused.subtract(changed)
        dock[pid] = targets.filter(changed.contains)
        desktop.removeAll { $0.pid == pid }
    }
}
