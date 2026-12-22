import SwiftUI

struct OverviewPage: View {
    @ObservedObject var model: SettingsModel
    private var state: PanelState { model.state }
    private var preferences: Preferences { state.preferences }

    var body: some View {
        SettingGroup {
            if state.trusted {
                Button { model.page = .desktop } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 7) {
                            Text(preferences.shortcut == .off
                                 ? bilingual("桌面快捷键已关闭", "Desktop shortcut off")
                                 : bilingual("一键回到桌面", "Show the desktop"))
                                .font(.system(size: 16, weight: .semibold))
                            Hint(preferences.shortcut == .off
                                 ? bilingual("仍可从菜单栏收起和恢复窗口。", "You can still use the menu bar.")
                                 : state.registered
                                 ? bilingual("再按一次，恢复刚才的窗口。", "Press again to restore your windows.")
                                 : bilingual("快捷键已被占用，点此更换。", "Shortcut in use. Choose another."))
                        }
                        Spacer(minLength: 0)
                        if preferences.shortcut != .off { Keycaps(shortcut: preferences.shortcut) }
                        else { chevron }
                    }
                    .padding(.horizontal, 5).frame(minHeight: 106).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(bilingual("设置桌面快捷键", "Change desktop shortcut"))
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text(bilingual("允许归窗控制窗口", "Allow window control")).font(.system(size: 16, weight: .semibold))
                    Hint(bilingual("在「辅助功能」中打开归窗，即可使用快捷键和程序坞点击。无需开启屏幕录制。",
                                   "Allow Guichuang in Accessibility to use the shortcut and Dock clicks. Screen Recording is not needed."))
                    Button(bilingual("打开辅助功能设置…", "Open Accessibility Settings…")) { model.send(.requestAccess) }
                        .padding(.top, 3)
                }
                .padding(.vertical, 18).padding(.horizontal, 4)
            }
        }
        SettingGroup {
            if state.trusted {
                SettingRow(bilingual("辅助功能", "Accessibility")) {
                    Text(bilingual("已允许", "Allowed")).foregroundStyle(.secondary)
                }
            } else {
                navigation(.desktop, value: preferences.shortcut.label)
            }
            Divider()
            navigation(.dock, value: dockStatus)
            Divider()
            navigation(.exceptions, value: exceptionStatus)
            Divider()
            navigation(.general, name: local("登录时打开"), value: state.login == .approval
                       ? bilingual("等待批准", "Needs approval")
                       : state.login == .on ? bilingual("已开启", "On") : bilingual("已关闭", "Off"))
        }
        if !state.trusted {
            Hint(bilingual("更新后仍提示授权？请在辅助功能列表中移除旧条目，再添加归窗。",
                           "Already enabled after an update? Remove the old Accessibility entry and add Guichuang again."))
        }
    }

    private var dockStatus: String {
        if !preferences.clickEnabled { return bilingual("已关闭", "Off") }
        if state.originalRunning { return bilingual("由 DockMinimize 接管", "Handled by DockMinimize") }
        if !state.trusted { return bilingual("等待授权", "Access needed") }
        if !state.monitoring { return bilingual("暂不可用", "Unavailable") }
        return preferences.frontOnly ? bilingual("只收起最前窗口", "Front window only")
                                     : bilingual("收起当前应用的全部窗口", "All windows of the app")
    }

    private var exceptionStatus: String {
        let count = preferences.excluded.count
        if count == 0 { return bilingual("无", "None") }
        return bilingual("\(count) 个应用", count == 1 ? "1 app" : "\(count) apps")
    }

    private func navigation(_ page: SettingsPage, name: String? = nil, value: String) -> some View {
        Button { model.page = page } label: {
            SettingRow(name ?? page.title) {
                HStack(spacing: 8) {
                    Text(value).foregroundStyle(.secondary)
                    chevron
                }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
    }
}

struct DockPage: View {
    @ObservedObject var model: SettingsModel
    private var preferences: Preferences { model.state.preferences }

    var body: some View {
        let title = bilingual("点击图标切换窗口", "Toggle windows with Dock clicks")
        SettingGroup {
            SettingRow(title, bilingual("单击前台应用的图标收起窗口，再点一次恢复。", "Click the active app’s icon to minimize. Click again to restore.")) {
                SwitchControl(title, preferences.clickEnabled) { model.send(.dock($0)) }
            }
            Divider()
            let scope = bilingual("收起范围", "Minimize")
            SettingRow(scope) {
                Picker(scope, selection: Binding(get: { preferences.frontOnly }, set: { model.send(.frontOnly($0)) })) {
                    Text(bilingual("当前应用的全部窗口", "All windows of the app")).tag(false)
                    Text(bilingual("仅最前面的窗口", "Front window only")).tag(true)
                }
                .labelsHidden().disabled(!preferences.clickEnabled)
            }
        }
        if preferences.clickEnabled && model.state.originalRunning {
            SettingGroup {
                VStack(alignment: .leading, spacing: 10) {
                    Hint(bilingual("DockMinimize 正在处理点击，归窗已暂停此功能。", "DockMinimize is handling clicks. Guichuang is paused."))
                    Button(model.state.trusted ? local("退出 DockMinimize 并接管图标点击")
                           : model.state.pendingSwitch ? bilingual("取消接管", "Cancel takeover")
                           : local("授权后退出 DockMinimize 并接管图标点击")) { model.send(.takeOver) }
                }.padding(.vertical, 14)
            }
        }
        Hint(bilingual("点击后台应用会先切到它。右键、拖动和按住修饰键点击仍由系统处理。",
                       "Click a background app to bring it forward. Right-clicks, drags and clicks with modifier keys keep their usual behavior."))
    }
}

struct DesktopPage: View {
    @ObservedObject var model: SettingsModel
    private var preferences: Preferences { model.state.preferences }

    var body: some View {
        let title = local("桌面快捷键")
        SettingGroup {
            SettingRow(title) {
                HStack(spacing: 8) {
                    Picker(title, selection: Binding(get: { preferences.shortcut }, set: { model.send(.shortcut($0)) })) {
                        ForEach(preferences.shortcutChoices, id: \.self) { key in
                            Text(key.label).tag(key)
                        }
                    }.labelsHidden().frame(minWidth: 92)
                    ShortcutRecorder(current: preferences.shortcut, onChange: { model.send(.shortcut($0)) },
                                     onRecording: { model.send(.recording($0)) })
                }
            }
            Divider()
            let focus = bilingual("恢复时回到原窗口", "Return to the original window")
            SettingRow(focus, bilingual("将收起前正在使用的窗口放回最前面。", "Bring the window you were using back to the front.")) {
                SwitchControl(focus, preferences.refocus) { model.send(.refocus($0)) }
            }
        }
        if model.state.trusted && !model.state.registered && preferences.shortcut != .off {
            Text(bilingual("快捷键已被占用，请换一组。", "Shortcut in use. Choose another.")).foregroundStyle(.orange)
        }
        VStack(alignment: .leading, spacing: 10) {
            Hint(bilingual("按一次收起当前桌面的普通窗口，再按一次只恢复刚才收起的那一批。已经最小化的窗口保持原样。",
                           "Press once to minimize windows on this desktop. Press again to restore just that group. Previously minimized windows stay minimized."))
            if preferences.shortcut != .off {
                Hint(preferences.shortcut == .commandD
                     ? bilingual("使用 ⌘D 后，浏览器的收藏和访达的复制文件快捷键会被占用。",
                                 "⌘D takes over bookmarking in browsers and Duplicate in Finder.")
                     : bilingual("全局快捷键会优先于应用内的同名快捷键。", "The global shortcut takes precedence over app shortcuts."))
            }
        }
    }
}
