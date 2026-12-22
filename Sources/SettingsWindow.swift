import AppKit
import SwiftUI

enum SettingsPage: Int, CaseIterable {
    case overview, dock, desktop, exceptions, general, about

    var title: String {
        switch self {
        case .overview: return bilingual("运行状态", "Overview")
        case .dock: return bilingual("程序坞", "Dock")
        case .desktop: return bilingual("显示桌面", "Show Desktop")
        case .exceptions: return bilingual("应用例外", "Exceptions")
        case .general: return bilingual("通用", "General")
        case .about: return bilingual("关于归窗", "About")
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "waveform.path.ecg"
        case .dock: return "dock.rectangle"
        case .desktop: return "macwindow.on.rectangle"
        case .exceptions: return "square.on.square.dashed"
        case .general: return "gearshape"
        case .about: return "info.circle"
        }
    }
}

final class SettingsModel: ObservableObject {
    @Published var state: PanelState
    @Published var page = SettingsPage.overview
    let send: (SettingsAction) -> Void

    init(state: PanelState, send: @escaping (SettingsAction) -> Void) {
        self.state = state
        self.send = send
    }
}

final class SettingsWindow: NSWindow {
    let model: SettingsModel

    init(state: PanelState, send: @escaping (SettingsAction) -> Void) {
        model = SettingsModel(state: state, send: send)
        super.init(contentRect: NSRect(x: 0, y: 0, width: 736, height: 488),
                   styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView, .resizable],
                   backing: .buffered, defer: false)
        title = local("归窗")
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        titlebarSeparatorStyle = .none
        isReleasedWhenClosed = false
        isRestorable = false
        isMovableByWindowBackground = true
        collectionBehavior = [.moveToActiveSpace, .fullScreenNone]
        let hosting = NSHostingView(rootView: SettingsView(model: model).ignoresSafeArea())
        hosting.sizingOptions = []
        // Keep AppKit in charge of resizing when a page changes its intrinsic size.
        let container = NSView(frame: contentView!.bounds)
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        contentView = container
        contentMinSize = NSSize(width: 684, height: 454)
        contentMaxSize = NSSize(width: 920, height: 760)
        center()
    }

    func update(_ state: PanelState) {
        if model.state != state {
            model.state = state
            title = local("归窗")
        }
    }

    func present() {
        if !model.state.trusted { model.page = .overview }
        if isMiniaturized { deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }

    override func close() {
        model.send(.recording(false))
        super.close()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if attachedSheet == nil, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

private struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

private struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var hovered: SettingsPage?
    private var preferences: Preferences { model.state.preferences }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider().background(Color(nsColor: .windowBackgroundColor))
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(model.page.title).font(.system(size: 21, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if model.page == .overview { StatusLabel(health: model.state.health) }
                }
                .padding(.horizontal, 32).padding(.top, 40).padding(.bottom, 20)
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        switch model.page {
                        case .overview: OverviewPage(model: model)
                        case .dock: DockPage(model: model)
                        case .desktop: DesktopPage(model: model)
                        case .exceptions: ExceptionsPage(model: model)
                        case .general: GeneralPage(model: model)
                        case .about: AboutPage()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 32).padding(.vertical, 2).padding(.bottom, 16)
                }
                .id(model.page)
                .scrollBounceBehavior(.basedOnSize)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .id(preferences.language)
        .environment(\.locale, Locale(identifier: AppLanguage.usesChinese ? "zh-Hans" : "en"))
        .toggleStyle(.switch)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40)
                Text(local("归窗")).font(.system(size: 16, weight: .semibold))
            }
            .padding(.leading, 6).padding(.bottom, 19).padding(.top, 36)
            ForEach(SettingsPage.allCases, id: \.self) { page in
                if page == .general {
                    Divider().padding(.horizontal, 10).padding(.vertical, 10)
                }
                let selected = model.page == page
                Button {
                    model.page = page
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: page.symbol)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(selected ? .primary : .secondary)
                            .frame(width: 21)
                        Text(page.title).font(.system(size: 13, weight: selected ? .medium : .regular))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10).frame(height: 34)
                    .background(.primary.opacity(selected ? 0.10 : hovered == page ? 0.045 : 0),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { inside in
                    if inside { hovered = page } else if hovered == page { hovered = nil }
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer(minLength: 6)
        }
        .padding(.horizontal, 12).frame(width: 180)
        .background(SidebarMaterial())
    }
}

private struct StatusLabel: View {
    let health: PanelState.Health
    private var label: String {
        switch health {
        case .permission: return bilingual("等待授权", "Access needed")
        case .conflict: return bilingual("快捷键冲突", "Shortcut in use")
        case .unavailable: return bilingual("点击已暂停", "Dock clicks paused")
        case .paused: return bilingual("已暂停", "Paused")
        case .working: return bilingual("运行正常", "Active")
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(health == .working ? Color.green : health == .paused ? .secondary : .orange)
                .frame(width: 7, height: 7).accessibilityHidden(true)
            Text(label).font(.callout).foregroundStyle(.secondary)
        }
    }
}
