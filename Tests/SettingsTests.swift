import AppKit

// Only this process's own views are drawn. No global hotkeys or system actions.
@main
@MainActor
struct SettingsTests {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let icon = URL(fileURLWithPath: "Resources/Guichuang.png")
        if let image = NSImage(contentsOf: icon) { app.applicationIconImage = image }
        var state = PanelState(trusted: true, registered: true, monitoring: true, login: .on)
        state.preferences.language = .chinese
        AppLanguage.current = .chinese
        let window = SettingsWindow(state: state) { action in
            if case .recording(false) = action { return }
            preconditionFailure("The preview should not trigger actions")
        }
        window.animationBehavior = .none
        let destination = ProcessInfo.processInfo.environment["GUICHUANG_SNAPSHOTS"]
        func draw(_ name: String) {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.13))
            guard let view = window.contentView else { fatalError("Missing content") }
            window.displayIfNeeded()
            view.layoutSubtreeIfNeeded()
            precondition(window.isVisible && view.bounds.width >= 680 && view.bounds.height >= 440)
            precondition(window.contentMinSize.width >= 680)
            if let destination {
                let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                view.cacheDisplay(in: view.bounds, to: rep)
                let image = rep.representation(using: .png, properties: [:])!
                try! image.write(to: URL(fileURLWithPath: destination).appendingPathComponent(name + ".png"))
            }
        }
        DispatchQueue.main.async {
            window.appearance = NSAppearance(named: .aqua)
            window.present()
            for page in SettingsPage.allCases {
                window.model.page = page
                draw("zh-\(page)")
            }
            window.close()
            precondition(!window.isVisible)
            state.trusted = false
            window.update(state)
            window.present()
            precondition(window.model.page == .overview)
            draw("zh-access")
            state.trusted = true
            state.preferences.language = .english
            state.preferences.shortcut = .controlOptionCommandD
            state.preferences.excluded = ["com.apple.finder", "example.missing"]
            AppLanguage.current = .english
            window.update(state)
            window.appearance = NSAppearance(named: .darkAqua)
            window.setContentSize(window.contentMinSize)
            for page in SettingsPage.allCases {
                window.model.page = page
                draw("en-\(page)")
            }
            window.close()
            print("SettingsTests passed (six pages, light/dark, language switch, access, close and reopen)")
            exit(0)
        }
        app.run()
    }
}
