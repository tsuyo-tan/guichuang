// 归窗, a window-only derivative of oidd/DockMinimize, MIT.
// AppDelegate, AccessibilityManager and MenuBarController are combined here.
import AppKit
import ServiceManagement
import ApplicationServices

final class Guichuang: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = UserDefaults.standard
    private let worker = DispatchQueue(label:"org.guichuang.mac.windows", qos:.userInitiated)
    private let actions = WindowSwitch(os:AXWindows())
    private var item: NSStatusItem!
    private var timer: Timer?
    private var notice: NSWindow?
    private var ready = false
    private var registered = false
    private var canRestore = false
    private var originalRunning = false
    private var pendingSwitch = false
    private let originalID = "com.dockminimize.app"
    private var clickEnabled: Bool { settings.object(forKey:"dockClick") as? Bool ?? true }
    private var shortcut: DesktopShortcut {
        DesktopShortcut(rawValue:settings.string(forKey:"shortcut") ?? "") ?? .commandD
    }
    private lazy var key = DesktopHotKey { [weak self] in self?.toggle() }
    private lazy var clicks = DockClicks { [weak self] app, wasFront, windows in
        guard let self, self.ready, self.clickEnabled, !self.originalRunning else { return }
        let pid = app.processIdentifier
        self.run { actions in
            if !app.isTerminated { actions.dockClick(pid:pid, wasFront:wasFront, before:windows) }
        }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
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
        if !ready { showSetup() }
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
        notice?.orderOut(nil)
        run { $0.toggleDesktop(frontmost:pid) }
    }

    @objc private func check() {
        let trusted = AXIsProcessTrusted()
        let original = NSRunningApplication.runningApplications(withBundleIdentifier:originalID)
            .filter { !$0.isTerminated }
        originalRunning = !original.isEmpty
        if trusted != ready {
            ready = trusted
            if ready {
                notice?.close()
                if pendingSwitch { takeOver() }
            } else {
                key.stop()
                registered = false
                clicks.stop()
            }
        }
        if ready && !registered { registered = key.register(shortcut) }
        if ready && clickEnabled && !originalRunning {
            if !clicks.isAlive { clicks.start() }
        } else if clicks.isAlive { clicks.stop() }
        item.button?.toolTip = local("归窗") + " · " + local(status)
    }

    private var status: String {
        if !ready { return "等待辅助功能授权" }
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
        run { $0.clearForNewSpace() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        key.stop()
        clicks.stop()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    func applicationShouldHandleReopen(_ sender:NSApplication, hasVisibleWindows flag:Bool) -> Bool {
        if !ready { showSetup() } else { item.button?.performClick(nil) }
        return true
    }

    private func showSetup() {
        if notice == nil {
            let width: CGFloat = 454
            let panel = NSWindow(contentRect:NSRect(x:0,y:0,width:width,height:304),
                                 styleMask:[.titled,.closable,.fullSizeContentView],backing:.buffered,defer:false)
            panel.title = local("归窗")
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isReleasedWhenClosed = false
            panel.isMovableByWindowBackground = true
            func label(_ text:String,y:CGFloat,height:CGFloat,points:CGFloat,bold:Bool = false) {
                let view = NSTextField(wrappingLabelWithString:local(text))
                view.font = .systemFont(ofSize:points,weight:bold ? .semibold:.regular)
                view.frame = NSRect(x:28,y:y,width:width-56,height:height)
                view.textColor = bold ? .labelColor : .secondaryLabelColor
                panel.contentView?.addSubview(view)
            }
            label(shortcut == .off ? "控制桌面窗口" : bilingual("用 " + shortcut.label + " 回到桌面", "Show Desktop with " + shortcut.label),y:229,height:30,points:21,bold:true)
            label("按一次收起可最小化的窗口，再按一次恢复。\n点前台应用的程序坞图标，也能收起和恢复它。",y:170,height:48,points:14)
            label("请在「辅助功能」里允许归窗控制窗口。\n仅在本机运行，无需录屏。可以从菜单栏更换快捷键。",y:117,height:46,points:12)
            if originalRunning && clickEnabled {
                let replace = NSButton(checkboxWithTitle:local("授权后退出 DockMinimize，由归窗处理图标点击"),target:self,action:#selector(changeSwitch(_:)))
                replace.state = .off
                replace.frame = NSRect(x:26,y:81,width:402,height:24)
                replace.tag = 12
                panel.contentView?.addSubview(replace)
            }
            let settingsButton = NSButton(title:local("打开辅助功能设置"),target:self,action:#selector(requestAccess))
            settingsButton.bezelStyle = .rounded
            settingsButton.keyEquivalent = "\r"
            settingsButton.frame = NSRect(x:225,y:21,width:212,height:34)
            panel.contentView?.addSubview(settingsButton)
            let cancel = NSButton(title:local("稍后"),target:panel,action:#selector(NSWindow.performClose(_:)))
            cancel.bezelStyle = .rounded
            cancel.frame = NSRect(x:141,y:21,width:82,height:34)
            panel.contentView?.addSubview(cancel)
            panel.center()
            notice = panel
        }
        NSApp.activate(ignoringOtherApps:true)
        notice?.makeKeyAndOrderFront(nil)
    }

    @objc private func changeSwitch(_ sender:NSButton) {
        pendingSwitch = sender.state == .on
    }

    @objc private func requestAccess() {
        guard !AXIsProcessTrusted() else { check(); return }
        if notice?.isVisible == true, let box = notice?.contentView?.viewWithTag(12) as? NSButton {
            pendingSwitch = box.state == .on && clickEnabled
        }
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
        add("归窗")
        add(status)
        if !ready { add("打开辅助功能设置…", #selector(requestAccess)) }
        menu.addItem(.separator())
        add(canRestore ? "恢复刚才的窗口" : "最小化当前桌面的窗口",#selector(toggle)).isEnabled = ready
        let choices = NSMenu()
        let submenu = add(bilingual("桌面快捷键　","Desktop shortcut    ") + shortcut.label)
        submenu.isEnabled = true
        submenu.submenu = choices
        for option in DesktopShortcut.allCases {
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
            (notice?.contentView?.viewWithTag(12) as? NSButton)?.state = pendingSwitch ? .on : .off
            return
        }
        pendingSwitch = false
        // Only triggered by a menu choice, or checked setup option.
        for app in NSRunningApplication.runningApplications(withBundleIdentifier:originalID) {
            if app.bundleURL?.lastPathComponent == "DockMinimize.app" { app.terminate() }
        }
    }

    @objc private func selectKey(_ sender:NSMenuItem) {
        guard let value = sender.representedObject as? String,
              let newKey = DesktopShortcut(rawValue:value) else { return }
        if ready && !key.register(newKey) {
            error("这个快捷键已被占用，原来的选择已保留。")
            return
        }
        registered = ready
        settings.set(value,forKey:"shortcut")
        notice?.close()
        notice = nil
        check()
    }

    @objc private func toggleClick() {
        settings.set(!clickEnabled,forKey:"dockClick")
        pendingSwitch = false
        check()
    }

    private func error(_ message:String) {
        let alert = NSAlert()
        alert.messageText = local(message)
        alert.runModal()
    }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func toggleLogin() {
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
