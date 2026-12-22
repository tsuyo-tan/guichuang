import AppKit

// Pure fixtures only. No event tap, AX queries, real windows or permissions.
@main enum DockClickTests {
    static func main() {
        edges()
        gestures()
        identity()
        windowOrder()
        print("PASS Dock edges, press/release ordering, cancellation, app identity and window snapshots")
    }

    static func edges() {
        let screens = [CGRect(x: 0, y: 0, width: 1440, height: 900),
                       CGRect(x: -1920, y: -180, width: 1920, height: 1080),
                       CGRect(x: 100, y: 900, width: 1280, height: 800)]
        func hit(_ x: CGFloat, _ y: CGFloat, _ edge: String? = nil, _ size: CGFloat = 48) -> Bool {
            DockHit.nearEdge(CGPoint(x: x, y: y), displays: screens, edge: edge, size: size)
        }
        precondition(hit(600, 894))                 // Auto-hidden Dock is now showing.
        precondition(hit(-900, 1050, "bottom"))     // Offset secondary display.
        precondition(hit(650, -15, "bottom"))       // Display above the primary.
        precondition(hit(-1910, 250, "left"))
        precondition(hit(1435, 545, "right"))
        precondition(!hit(600, 780) && hit(600, 780, "bottom", 128))
        precondition(!hit(600, 450) && !hit(1435, 545, "left"))
        precondition(!hit(-1900, 1200, "left"))
        precondition(!DockHit.nearEdge(.zero, displays: [], edge: "left", size: 48))
    }

    static func gestures() {
        typealias Press = DockPress<Int>
        let point = CGPoint(x: 250, y: 896)
        let start: UInt64 = 8_000_000_000
        for f: CGEventFlags in [.maskCommand, .maskControl, .maskShift, .maskAlternate, .maskSecondaryFn] {
            precondition(Press(point, at: start, flags: f) == nil)
        }
        let early = Press(point, at: start, flags: [])!
        precondition(early.resolve(100, for: start) == nil)
        precondition(!early.accepts(point, at: start, flags: .maskControl))
        precondition(!early.accepts(point, at: start - 1, flags: []))
        precondition(!early.accepts(point, at: start + 500_000_000, flags: []))
        precondition(!early.accepts(CGPoint(x: 300, y: 896), at: start + 1, flags: []))
        precondition(early.accepts(CGPoint(x: 251, y: 896), at: start + 130_000_000, flags: []))
        precondition(early.release() == 100 && !early.accepts(point, at: start + 150_000_000, flags: []))
        let late = Press(point, at: start + 1, flags: .maskAlphaShift)!
        precondition(late.release() == nil)
        let next = Press(point, at: start + 2, flags: [])!
        precondition(late.resolve(100, for: start) == nil) // Old lookup cannot complete a new click.
        precondition(late.resolve(101, for: start + 1) == 101)
        precondition(next.resolve(102, for: start + 2) == nil && next.release() == 102)
    }

    static func identity() {
        let url = URL(fileURLWithPath: "/Applications/Example.app/", isDirectory: true)
        let other = URL(fileURLWithPath: "/Other/Example.app", isDirectory: true)
        let a = DockHit.App(pid: 40, url: url, bundle: "test.example")
        let b = DockHit.App(pid: 41, url: other, bundle: "test.example")
        precondition(DockHit.match(url: url, bundle: nil, running: [a, b]) == 40)
        precondition(DockHit.match(url: nil, bundle: a.bundle, running: [a]) == 40)
        precondition(DockHit.match(url: nil, bundle: a.bundle, running: [a, b]) == nil)
        precondition(DockHit.match(url: other, bundle: a.bundle, running: [a]) == nil)
        let exe = url.appendingPathComponent("Contents/MacOS/Example")
        let withExe = DockHit.App(pid: 42, url: url, bundle: a.bundle, executable: exe)
        precondition(DockHit.match(url: exe, bundle: nil, running: [withExe, b]) == 42)
        precondition(DockHit.match(url: url, bundle: nil, running: []) == nil)
        precondition(DockHit.match(url: nil, bundle: nil, running: [a]) == nil)
        precondition(DockHit.match(url: URL(string: "https://example.org"), bundle: a.bundle, running: [a]) == nil)
    }

    static func windowOrder() {
        func row(_ pid: Int, _ window: Int, _ layer: Int = 0) -> [String: Any] {
            [kCGWindowOwnerPID as String: pid, kCGWindowNumber as String: window, kCGWindowLayer as String: layer]
        }
        let result = DockHit.windowIDs([row(42, 105), row(50, 99), row(42, 34, 7),
                                        row(42, 18), row(42, 123, -1), row(50, 301), [:]])
        precondition(result == [42: [105, 18], 50: [99, 301]])
    }
}
