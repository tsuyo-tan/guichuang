// 归窗, a window-only derivative of oidd/DockMinimize, MIT.
// AppDelegate, AccessibilityManager and MenuBarController are combined here.
import AppKit
import ServiceManagement
import ApplicationServices

final class Guichuang: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var preferences = Preferences.load(from: .standard, legacy: UserDefaults(suiteName: "com.dockminimize.app"))
    private let worker = DispatchQueue(label:"org.guichuang.mac.windows", qos:.userInitiated)
    private lazy var actions = WindowSwitch(os: AXWindows(excluded: preferences.excluded))
    private var item: NSStatusItem!
    private var timer: Timer?
    private var panel: SettingsWindow?
    private var recording = false
    private var restorePanel = false
    private var panelWasKey = false
    private var ready = false
    private var registered = false
    private var canRestore = false
    private var originalRunning = false
    private var pendingSwitch = false
    private let originalID = "com.dockminimize.app"
    private var clickEnabled: Bool { preferences.clickEnabled }
    private var shortcut: DesktopShortcut { preferences.shortcut }
    private lazy var key = DesktopHotKey { [weak self] in self?.toggle() }
    private lazy var clicks = DockClicks { [weak self] app, wasFront, windows in
        guard let self, self.ready, self.clickEnabled, !self.originalRunning else { return }
        let pid = app.processIdentifier
        let frontOnly = self.preferences.frontOnly
        guard !self.preferences.excluded.contains(app.bundleIdentifier ?? "") else { return }
        let released = ProcessInfo.processInfo.systemUptime
        let queue = self.worker
        let timing = DockTiming(wait: { Thread.sleep(forTimeInterval:$0) },
                                schedule: { delay, verify in
            queue.asyncAfter(deadline:.now() + delay) { verify() }
        }, unchanged: {
            let elapsed = ProcessInfo.processInfo.systemUptime - released
            guard elapsed < 1.2, app.isActive, !app.isTerminated, !app.isHidden,
                  AXIsProcessTrusted() else { return false }
            // Only inspect elapsed time. Do not subscribe to or read keystrokes.
            return [CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]
                .allSatisfy { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType:$0) >= elapsed }
        })
        self.run { actions in
            if !app.isTerminated {
                actions.dockClick(pid:pid, wasFront:wasFront, before:windows, frontOnly:frontOnly, timing:timing)
            }
        }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        AppLanguage.current = preferences.language
        _ = actions // Initialize the worker's state with preferences on the main thread.
        let background = LaunchContext.isBackground(NSAppleEventManager.shared().currentAppleEvent)
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName:"rectangle.compress.vertical",accessibilityDescription:local("归窗"))
            ?? NSImage(systemSymbolName:"macwindow",accessibilityDescription:local("归窗"))
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self,selector:#selector(appExited(_:)),name:NSWorkspace.didTerminateApplicationNotification,object:nil)
        center.addObserver(self,selector:#selector(check),name:NSWorkspace.didLaunchApplicationNotification,object:nil)
        center.addObserver(self,selector:#selector(resume),name:NSWorkspace.didWakeNotification,object:nil)
        center.addObserver(self,selector:#selector(spaceChanged),name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        check()
        timer = Timer.scheduledTimer(withTimeInterval:2,repeats:true) { [weak self] _ in self?.check() }
        timer?.tolerance = 0.35
        if !background { showSettings() }
    }

    private func run(_ action:@escaping (WindowSwitch)->Void) {
        guard ready else { return }
        worker.async { [weak self] in
            guard let self, AXIsProcessTrusted() else { return }
            action(self.actions)
            let hasWindows = !self.actions.desktop.isEmpty
            DispatchQueue.main.async { [weak self] in self?.canRestore = hasWindows }
        }
    }

    @objc private func toggle() {
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard ready, !recording, panel?.attachedSheet == nil else { return }
        let refocus = preferences.refocus
        if restorePanel {
            let activate = panelWasKey && refocus
            restorePanel = false
            // There may be no other windows. A restore must never start a new cycle.
            run { [weak self] actions in
                actions.restoreDesktop(refocus: refocus && !activate)
                DispatchQueue.main.async { [weak self] in
                    guard let panel = self?.panel, !panel.isVisible else { return }
                    if activate { panel.present() } else { panel.orderBack(nil) }
                }
            }
            return
        }
        if !canRestore, let panel, panel.isVisible, panel.isOnActiveSpace, !panel.isMiniaturized {
            restorePanel = true
            panelWasKey = panel.isKeyWindow
            panel.orderOut(nil)
        }
        run { $0.toggleDesktop(frontmost: pid, refocus: refocus) }
    }

    @objc private func check() {
        let trusted = AXIsProcessTrusted()
        let original = NSRunningApplication.runningApplications(withBundleIdentifier:originalID)
            .filter { !$0.isTerminated }
        originalRunning = !original.isEmpty
        if trusted != ready {
            ready = trusted
            if ready {
                if pendingSwitch { takeOver() }
            } else {
                key.stop()
                registered = false
                clicks.stop()
            }
        }
        if ready && !recording && !registered { registered = key.register(shortcut) }
        if ready && clickEnabled && !originalRunning {
            if !clicks.isAlive { clicks.start() }
        } else if clicks.isAlive { clicks.stop() }
        item.button?.toolTip = local("归窗") + " · " + local(status)
        if let panel, panel.isVisible { panel.update(panelState()) }
    }

    private var status: String {
        if !ready { return "等待辅助功能授权" }
        if recording { return bilingual("正在录制快捷键", "Recording shortcut") }
        if !registered { return "快捷键被占用，可在菜单中更换" }
        if clickEnabled && originalRunning { return "程序坞点击仍由 DockMinimize 处理" }
        if clickEnabled && !clicks.isAlive { return "程序坞点击暂不可用" }
        return shortcut == .off ? "桌面快捷键已关闭" : shortcut.label + bilingual(" 最小化或恢复"," Minimize or restore")
    }

    @objc private func appExited(_ note:Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        let pid = app.processIdentifier
        run { $0.forget(pid:pid) }
        if app.bundleIdentifier == originalID { check() }
    }

    @objc private func resume() {
        clicks.stop()
        key.stop()
        registered = false
        check()
    }

    @objc private func spaceChanged() {
        restorePanel = false
        run { $0.clearForNewSpace() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        key.stop()
        clicks.stop()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    func applicationShouldHandleReopen(_ sender:NSApplication, hasVisibleWindows flag:Bool) -> Bool {
        showSettings()
        return false
    }

    private func panelState() -> PanelState {
        let status = SMAppService.mainApp.status
        return PanelState(preferences: preferences, trusted: ready, registered: registered || recording,
                          monitoring: clicks.isAlive, originalRunning: originalRunning, pendingSwitch: pendingSwitch,
                          login: status == .enabled ? .on : (status == .requiresApproval ? .approval : .off))
    }

    @objc private func showSettings() {
        check()
        restorePanel = false
        if panel == nil {
            panel = SettingsWindow(state: panelState()) { [weak self] in self?.handle($0) }
        }
        panel?.update(panelState())
        panel?.present()
    }

    private func handle(_ action: SettingsAction) {
        switch action {
        case .requestAccess: requestAccess(); return
        case .toggleLogin: toggleLogin(); return
        case .takeOver: takeOver(); check(); return
        case .recording(let active):
            guard active != recording else { return }
            recording = active
            if active { key.stop(); registered = false }
            check()
            return
        case .shortcut(let choice):
            guard !recording else { return }
            if ready && !key.register(choice) {
                error("这个快捷键已被占用，原来的选择已保留。")
                return
            }
            registered = ready
            preferences.shortcut = choice
        case .dock(let enabled):
            preferences.clickEnabled = enabled
            pendingSwitch = false
        case .frontOnly(let enabled): preferences.frontOnly = enabled
        case .refocus(let enabled): preferences.refocus = enabled
        case .language(let language):
            preferences.language = language
            AppLanguage.current = language
            item.button?.image?.accessibilityDescription = local("归窗")
        case .exclusions(let ids):
            preferences.excluded = ids
            worker.async { [weak self] in
                guard let self else { return }
                self.actions.updateExcluded(ids)
                let hasWindows = !self.actions.desktop.isEmpty
                DispatchQueue.main.async { [weak self] in self?.canRestore = hasWindows }
            }
        }
        preferences.save(to: .standard)
        check()
    }

    @objc private func requestAccess() {
        guard !AXIsProcessTrusted() else { check(); return }
        // macOS presents its own consent dialog. No changes are made to the privacy database.
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func menuNeedsUpdate(_ menu:NSMenu) {
        check()
        menu.removeAllItems()
        menu.autoenablesItems = false
        @discardableResult func add(_ text:String, _ selector:Selector? = nil) -> NSMenuItem {
            let row = NSMenuItem(title:local(text),action:selector,keyEquivalent:"")
            row.target = self
            row.isEnabled = selector != nil
            menu.addItem(row)
            return row
        }
        add("打开归窗…", #selector(showSettings)).keyEquivalent = ","
        add(status)
        if !ready { add("打开辅助功能设置…", #selector(requestAccess)) }
        menu.addItem(.separator())
        add((canRestore || restorePanel) ? "恢复刚才的窗口" : "最小化当前桌面的窗口", #selector(toggle))
            .isEnabled = ready && !recording && panel?.attachedSheet == nil
        let choices = NSMenu()
        let submenu = add(bilingual("桌面快捷键　","Desktop shortcut    ") + shortcut.label)
        submenu.isEnabled = !recording
        submenu.submenu = choices
        for option in preferences.shortcutChoices {
            let row = NSMenuItem(title:option.label,action:#selector(selectKey(_:)),keyEquivalent:"")
            row.target = self
            row.representedObject = option.rawValue
            row.state = option == shortcut ? .on : .off
            choices.addItem(row)
        }
        let click = add("点击程序坞图标切换窗口",#selector(toggleClick))
        click.state = clickEnabled ? .on : .off
        if originalRunning && clickEnabled {
            let title = ready ? "退出 DockMinimize 并接管图标点击" : "授权后退出 DockMinimize 并接管图标点击"
            add(title,#selector(takeOver)).state = pendingSwitch ? .on : .off
        }
        menu.addItem(.separator())
        let service = SMAppService.mainApp
        let login = add(service.status == .requiresApproval ? "在系统设置中允许登录启动…" : "登录时打开",#selector(toggleLogin))
        login.state = service.status == .enabled ? .on : .off
        add("退出归窗", #selector(quit))
    }

    @objc private func takeOver() {
        if !ready {
            pendingSwitch.toggle()
            return
        }
        pendingSwitch = false
        // Only triggered by an explicit menu or settings choice.
        for app in NSRunningApplication.runningApplications(withBundleIdentifier:originalID) {
            if app.bundleURL?.lastPathComponent == "DockMinimize.app" { app.terminate() }
        }
    }

    @objc private func selectKey(_ sender:NSMenuItem) {
        guard let value = sender.representedObject as? String,
              let newKey = DesktopShortcut(rawValue:value) else { return }
        handle(.shortcut(newKey))
    }

    @objc private func toggleClick() { handle(.dock(!clickEnabled)) }

    private func error(_ message:String) {
        let alert = NSAlert()
        alert.messageText = local(message)
        if let panel, panel.isVisible { alert.beginSheetModal(for: panel) }
        else { alert.runModal() }
    }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func toggleLogin() {
        defer { check() }
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try service.register()
            }
        } catch { self.error("无法更改登录项，请在系统设置中检查。") }
    }
}

let application = NSApplication.shared
// Read-only diagnostic, no consent prompt or window operations.
if CommandLine.arguments.contains("--access-status") {
    let allowed = AXIsProcessTrusted()
    print(allowed ? "access enabled" : "access required")
    exit(allowed ? 0 : 1)
}
if CommandLine.arguments.contains("--check-test-windows") {
    application.setActivationPolicy(.accessory)
    DispatchQueue.global(qos:.userInitiated).async {
        let ok = WindowTrial.run()
        print(ok ? "PASS fixtures" : "FAIL fixtures")
        exit(ok ? 0 : 1)
    }
    application.run()
    exit(1)
}
// Use the same Service Management registration as the menu, from the installed bundle.
// This explicit setup mode never launches a second window manager.
if CommandLine.arguments.contains("--enable-login") || CommandLine.arguments.contains("--login-status") {
    let service = SMAppService.mainApp
    if CommandLine.arguments.contains("--enable-login") &&
       (service.status == .notRegistered || service.status == .notFound) {
        do { try service.register() }
        catch { print("Login registration failed:", error.localizedDescription); exit(1) }
    }
    switch service.status {
    case .enabled: print("login enabled")
    case .requiresApproval: print("login pending user approval")
    case .notRegistered: print("login off")
    default: print("login unavailable")
    }
    exit(service.status == .enabled ? 0 : 1)
}

let delegate = Guichuang()
application.setActivationPolicy(.accessory)
application.delegate = delegate
application.run()
