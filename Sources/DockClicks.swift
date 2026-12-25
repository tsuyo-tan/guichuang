// Adapted from DockMinimize/DockEventMonitor.swift.
// Copyright (c) 2015-2026 oidd (DockMinimize), MIT. See ../LICENSES/DockMinimize-MIT.txt.
import AppKit
import ApplicationServices

// Quartz mouse and AX coordinates share a top-left origin on the primary display.
// This is only a cheap prefilter. Never treat a screen edge as an icon hit.
enum DockHit {
    static func nearEdge(_ point: CGPoint, displays: [CGRect], edge: String?, size: CGFloat) -> Bool {
        guard let top = displays.first?.maxY else { return false }
        let p = CGPoint(x: point.x, y: top - point.y)
        let radius = max(64, size) + 24 // leave room for a raised, magnified icon
        return displays.contains { frame in
            guard frame.minX <= p.x, p.x <= frame.maxX,
                  frame.minY <= p.y, p.y <= frame.maxY else { return false }
            switch edge {
            case "left": return p.x - frame.minX <= radius
            case "right": return frame.maxX - p.x <= radius
            default: return p.y - frame.minY <= radius
            }
        }
    }

    static func windowIDs(_ rows: [[String: Any]]) -> [pid_t: [CGWindowID]] {
        var result = [pid_t: [CGWindowID]]()
        for row in rows {
            guard row[kCGWindowLayer as String] as? Int == 0,
                  let owner = row[kCGWindowOwnerPID as String] as? NSNumber,
                  let id = row[kCGWindowNumber as String] as? NSNumber else { continue }
            result[owner.int32Value, default: []].append(id.uint32Value)
        }
        return result
    }

    static func frontmost(_ active: pid_t?, isDock: Bool, rows: [[String: Any]], regular: Set<pid_t>) -> pid_t? {
        if let active, !isDock { return active }
        for row in rows {
            guard row[kCGWindowLayer as String] as? Int == 0,
                  (row[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let pid = (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  regular.contains(pid) else { continue }
            return pid
        }
        return nil
    }

    // Retry only an actual messaging failure. A miss or a different owner is definitive.
    static func screenHit<T>(before deadline: DispatchTime, query: () -> (AXError, T?)) -> T? {
        guard DispatchTime.now() < deadline else { return nil }
        var (status, value) = query()
        if status == .cannotComplete, DispatchTime.now() < deadline {
            (status, value) = query()
        }
        return status == .success && DispatchTime.now() < deadline ? value : nil
    }

    struct App {
        let pid: pid_t
        let url: URL?
        let bundle: String?
        var executable: URL? = nil
    }

    // Never open an icon's target on disk. An ambiguous match is left to the Dock.
    static func match(url: URL?, bundle: String?, running: [App]) -> pid_t? {
        let matches: [App]
        if let url {
            guard url.isFileURL else { return nil }
            let path = url.path
            matches = running.filter { $0.url?.path == path || $0.executable?.path == path }
        } else if let bundle, !bundle.isEmpty {
            matches = running.filter { $0.bundle == bundle }
        } else {
            return nil
        }
        return matches.count == 1 ? matches[0].pid : nil
    }
}

// A released press lives until its own AX lookup completes, even if a new press begins.
final class DockPress<Hit> {
    private let start: CGPoint
    let timestamp: CGEventTimestamp
    private var released = false
    private var hit: Hit?
    private var icon: CGRect?
    private var minimum: CGPoint
    private var maximum: CGPoint
    private var needsFrame = false

    init?(_ point: CGPoint, at timestamp: CGEventTimestamp, flags: CGEventFlags) {
        guard Self.plain(flags) else { return nil }
        start = point
        minimum = point
        maximum = point
        self.timestamp = timestamp
    }

    private static func plain(_ flags: CGEventFlags) -> Bool {
        flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift, .maskSecondaryFn]).isEmpty
    }

    func accepts(_ point: CGPoint, at time: CGEventTimestamp, flags: CGEventFlags) -> Bool {
        let distance = hypot(point.x - start.x, point.y - start.y)
        guard !released, Self.plain(flags), time >= timestamp, time - timestamp < 450_000_000,
              distance <= 6 else { return false }
        // Track the whole path, including a brief excursion followed by a return.
        minimum = CGPoint(x: min(minimum.x, point.x), y: min(minimum.y, point.y))
        maximum = CGPoint(x: max(maximum.x, point.x), y: max(maximum.y, point.y))
        if distance > 3 { needsFrame = true }
        return true
    }

    private var confirmed: Hit? {
        // An exact accessibility hit stays valid if the magnified tile moved.
        guard needsFrame else { return hit }
        guard let icon, icon.contains(minimum), icon.contains(maximum) else { return nil }
        return hit
    }

    func release() -> Hit? {
        released = true
        return confirmed
    }

    func resolve(_ value: Hit, for time: CGEventTimestamp, frame: CGRect? = nil) -> Hit? {
        guard time == timestamp else { return nil }
        hit = value
        icon = frame
        return released ? confirmed : nil
    }
}

final class DockClicks {
    private struct Click {
        let app: NSRunningApplication
        let wasFront: Bool
        let windows: [CGWindowID]
    }

    private let onClick: (NSRunningApplication, Bool, [CGWindowID]) -> Void
    private let settings = UserDefaults(suiteName: "com.apple.dock")
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var press: DockPress<Click>?
    private let lookup = DispatchQueue(label: "org.guichuang.mac.hit", qos: .userInteractive)
    private var generation: UInt64 = 0

    init(onClick: @escaping (NSRunningApplication, Bool, [CGWindowID]) -> Void) {
        self.onClick = onClick
    }

    var isAlive: Bool {
        guard let tap else { return false }
        return CFMachPortIsValid(tap) && CGEvent.tapIsEnabled(tap: tap)
    }

    func start() {
        guard AXIsProcessTrusted() else { stop(); return }
        if isAlive { return }
        stop()
        let mouse: [CGEventType] = [.leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .otherMouseDown]
        let mask = mouse.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: .listenOnly, eventsOfInterest: mask, callback: { _, kind, event, info in
                if let info {
                    Unmanaged<DockClicks>.fromOpaque(info).takeUnretainedValue().receive(kind, event)
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
            let source = CFMachPortCreateRunLoopSource(nil, port, 0) else { return }
        self.tap = port
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
    }

    func stop() {
        generation &+= 1
        press = nil
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
    }

    deinit { stop() }

    private func receive(_ kind: CGEventType, _ event: CGEvent) {
        switch kind {
        case .leftMouseDown:
            press = nil
            let point = event.location, time = event.timestamp
            guard let down = DockPress<Click>(point, at: time, flags: event.flags) else { return }
            let size = settings?.integer(forKey: "tilesize") ?? 0
            let zoom = settings?.bool(forKey: "magnification") == true ? max(128, settings?.integer(forKey: "largesize") ?? 0) : 0
            guard DockHit.nearEdge(point, displays: NSScreen.screens.map(\.frame),
                                   edge: settings?.string(forKey: "orientation"), size: CGFloat(max(size, zoom))) else { return }
            press = down
            let workspace = NSWorkspace.shared
            let front = workspace.frontmostApplication
            let isDock = front?.bundleIdentifier == "com.apple.dock"
            let running = workspace.runningApplications
            let deadline = DispatchTime.now() + .milliseconds(350)
            let session = generation
            // Only the ambiguous case needs an immediate snapshot. Looking up its
            // foreground app after the Dock activates the target can reverse the click.
            let infer = front == nil || isDock
            let snapshot = infer ? Self.windowRows() : nil
            let regular = infer ? Set(running.filter { $0.activationPolicy == .regular && !$0.isHidden }
                                            .map(\.processIdentifier)) : []
            let known = front?.isHidden == false ? front?.processIdentifier : nil
            let activePID = DockHit.frontmost(known, isDock: isDock, rows: snapshot ?? [], regular: regular)
            lookup.async { [weak self] in
                guard DispatchTime.now() < deadline, let rows = snapshot ?? Self.windowRows() else { return }
                let windows = DockHit.windowIDs(rows)
                guard let (app, frame) = DockClicks.application(at: point, running: running, before: deadline)
                    else { return }
                let pid = app.processIdentifier
                let hit = Click(app: app, wasFront: activePID == pid, windows: windows[pid] ?? [])
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.generation == session, DispatchTime.now() < deadline else { return }
                    if let click = down.resolve(hit, for: time, frame: frame) { self.deliver(click) }
                }
            }
        case .leftMouseDragged, .leftMouseUp:
            guard press?.accepts(event.location, at: event.timestamp, flags: event.flags) == true else {
                press = nil
                return
            }
            if kind == .leftMouseUp {
                let click = press?.release()
                press = nil
                if let click { deliver(click) }
            }
        default:
            press = nil
            if kind == .tapDisabledByTimeout, let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        }
    }

    private func deliver(_ click: Click) {
        guard !click.app.isTerminated else { return }
        onClick(click.app, click.wasFront, click.windows)
    }

    private static func windowRows() -> [[String: Any]]? {
        CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]]
    }

    private static func iconFrame(_ item: AXUIElement) -> CGRect? {
        var values: CFArray?
        let attributes = [kAXPositionAttribute, kAXSizeAttribute] as CFArray
        guard AXUIElementCopyMultipleAttributeValues(item, attributes, [], &values) == .success,
              let pair = values as? [AnyObject], pair.count == 2,
              pair.allSatisfy({ CFGetTypeID($0) == AXValueGetTypeID() }) else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(pair[0] as! AXValue, .cgPoint, &origin),
              AXValueGetValue(pair[1] as! AXValue, .cgSize, &size),
              size.width > 0, size.height > 0 else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private static func application(at point: CGPoint, running: [NSRunningApplication],
                                    before deadline: DispatchTime) -> (NSRunningApplication, CGRect?)? {
        let system = AXUIElementCreateSystemWide()
        let element = DockHit.screenHit(before: deadline) {
            var element: AXUIElement?
            let status = AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &element)
            return (status, element)
        }
        var owner: pid_t = 0
        guard var item = element,
              AXUIElementGetPid(item, &owner) == .success,
              running.contains(where: { $0.processIdentifier == owner && $0.bundleIdentifier == "com.apple.dock" })
        else { return nil }
        AXUIElementSetMessagingTimeout(item, 0.1)
        func attribute(_ key: String) -> CFTypeRef? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(item, key as CFString, &value) == .success else { return nil }
            return value
        }
        // A badge may be the innermost hit. Only accept an actual enclosing application icon.
        for _ in 0..<3 {
            if attribute(kAXSubroleAttribute) as? String == kAXApplicationDockItemSubrole { break }
            guard let parent = attribute(kAXParentAttribute),
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else { return nil }
            item = parent as! AXUIElement
            AXUIElementSetMessagingTimeout(item, 0.1)
        }
        guard attribute(kAXSubroleAttribute) as? String == kAXApplicationDockItemSubrole else { return nil }
        let url = attribute(kAXURLAttribute) as? URL
        let bundle = url == nil ? attribute("AXBundleIdentifier") as? String : nil
        let apps = running.filter { !$0.isTerminated && $0.activationPolicy == .regular }
        let identities = apps.map { DockHit.App(pid: $0.processIdentifier, url: $0.bundleURL,
                                               bundle: $0.bundleIdentifier, executable: $0.executableURL) }
        guard let pid = DockHit.match(url: url, bundle: bundle, running: identities),
              let app = apps.first(where: { $0.processIdentifier == pid }),
              DispatchTime.now() < deadline else { return nil }
        return (app, iconFrame(item))
    }
}
