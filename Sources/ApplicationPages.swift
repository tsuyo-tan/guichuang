import SwiftUI
import UniformTypeIdentifiers

private let project = "https://github.com/tsuyo-tan/guichuang"
private let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"

struct ExceptionsPage: View {
    @ObservedObject var model: SettingsModel
    @State private var invalid = false
    private var ids: Set<String> { model.state.preferences.excluded }

    var body: some View {
        Hint(bilingual("归窗会跳过这些应用。桌面快捷键不影响它们，点击程序坞图标时沿用系统操作。",
                       "Guichuang leaves these apps alone. The desktop shortcut skips them and Dock clicks keep their normal behavior."))
        SettingGroup {
            if ids.isEmpty {
                VStack(spacing: 8) {
                    Text(bilingual("还没有例外应用", "No exceptions")).font(.headline)
                    Hint(bilingual("添加想一直留在桌面上的应用。", "Add an app you want to keep visible."))
                }
                .frame(maxWidth: .infinity, minHeight: 138)
            } else {
                ForEach(ids.sorted(), id: \.self) { id in
                    ExcludedApplication(id: id) { model.send(.exclusions(ids.subtracting([id]))) }
                    Divider()
                }
            }
            HStack {
                Button { addApplications() } label: {
                    Label(bilingual("添加应用…", "Add Apps…"), systemImage: "plus")
                }
                Spacer()
            }
            .padding(.vertical, 12)
        }
        if invalid {
            Hint(bilingual("未能添加的项目可能没有应用标识，或已由系统自动跳过。",
                           "Some items have no app identifier or are already excluded automatically."))
        }
    }

    private func addApplications() {
        guard let window = NSApp.keyWindow else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.prompt = bilingual("添加", "Add")
        panel.beginSheetModal(for: window) { result in
            guard result == .OK else { return }
            let additions = panel.urls.compactMap { url -> String? in
                guard let id = Bundle(url: url)?.bundleIdentifier, !id.isEmpty,
                      !AXWindows.ignored.contains(id) else { return nil }
                return id
            }
            invalid = additions.count != panel.urls.count
            if !additions.isEmpty { model.send(.exclusions(ids.union(additions))) }
        }
    }
}

private struct ExcludedApplication: View {
    let id: String
    let remove: () -> Void

    var body: some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        let name = url.map { FileManager.default.displayName(atPath: $0.path) } ?? id
        HStack(spacing: 10) {
            if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
                    .frame(width: 28, height: 28)
            } else {
                Image(systemName: "app.dashed").frame(width: 28, height: 28)
            }
            Text(name).lineLimit(1).truncationMode(.middle).help(id)
            Spacer()
            Button(action: remove) { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless).foregroundStyle(.secondary)
                .accessibilityLabel(bilingual("移除例外 ", "Remove exception for ") + name)
        }.frame(minHeight: 48)
    }
}

struct GeneralPage: View {
    @ObservedObject var model: SettingsModel
    @State private var check = Check.idle
    private enum Check: Equatable { case idle, checking, latest, newer(String), failed }

    var body: some View {
        let login = local("登录时打开")
        let language = bilingual("界面语言", "Language")
        SettingGroup {
            SettingRow(login, bilingual("登录后只在菜单栏运行。", "Start quietly in the menu bar.")) {
                if model.state.login == .approval {
                    Button(bilingual("前往批准…", "Approve…")) { model.send(.toggleLogin) }
                } else {
                    SwitchControl(login, model.state.login == .on) { _ in model.send(.toggleLogin) }
                }
            }
            Divider()
            SettingRow(language) {
                Picker(language, selection: Binding(get: { model.state.preferences.language },
                                                   set: { model.send(.language($0)) })) {
                    Text(bilingual("跟随系统", "System")).tag(AppLanguage.system)
                    Text("简体中文").tag(AppLanguage.chinese)
                    Text("English").tag(AppLanguage.english)
                }.labelsHidden().frame(minWidth: 120)
            }
        }
        SettingGroup {
            SettingRow(bilingual("版本 ", "Version ") + version, updateStatus) {
                if case .newer(let tag) = check {
                    Link(bilingual("查看 ", "View ") + tag, destination: URL(string: project + "/tree/" + tag)!)
                } else {
                    Button(check == .checking ? bilingual("正在检查…", "Checking…") : bilingual("检查更新", "Check for Updates")) {
                        check = .checking
                        Task {
                            do {
                                let tag = try await VersionCheck.latest(after: version)
                                check = tag.map(Check.newer) ?? .latest
                            } catch { check = .failed }
                        }
                    }.disabled(check == .checking)
                }
            }
        }
        Hint(bilingual("仅在点「检查更新」时连接 GitHub 查询公开版本。不会自动下载或安装。",
                       "Only Check for Updates contacts GitHub to look up public versions. Nothing is downloaded or installed automatically."))
    }

    private var updateStatus: String? {
        switch check {
        case .idle, .checking: return nil
        case .latest: return bilingual("未发现更新版本。", "No newer version found.")
        case .newer: return bilingual("GitHub 上有新版本源码。", "New source available on GitHub.")
        case .failed: return bilingual("暂时无法查询，请稍后重试。", "Couldn’t check. Please try again later.")
        }
    }
}

struct AboutPage: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 88, height: 88)
            Text(bilingual("归窗", "Guichuang")).font(.system(size: 20, weight: .semibold))
            Text(bilingual("版本 ", "Version ") + version).font(.callout).foregroundStyle(.secondary)
            Text(bilingual("一键回到桌面，再回到刚才的窗口。", "Show the desktop and return to the window you were using."))
                .padding(.vertical, 12).multilineTextAlignment(.center)
            HStack(spacing: 22) {
                Link(bilingual("GitHub 项目", "GitHub project"), destination: URL(string: project)!)
                Link("MITNC-1.0", destination: URL(string: project + "/blob/main/LICENSE")!)
            }
            Divider().padding(.vertical, 14)
            HStack(spacing: 4) {
                Hint(bilingual("基于", "Based on"))
                Link("oidd/DockMinimize", destination: URL(string: "https://github.com/oidd/DockMinimize")!).font(.callout)
                Hint(bilingual("开发", ""))
                Text("·").foregroundStyle(.secondary)
                Link("MIT", destination: URL(string: project + "/blob/main/LICENSES/DockMinimize-MIT.txt")!).font(.callout)
            }
        }
        .frame(maxWidth: .infinity)
    }
}
