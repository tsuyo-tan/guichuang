import Foundation

enum AppLanguage: String, CaseIterable {
    case system, chinese, english
    // All UI strings are resolved on the main thread.
    static var current: Self = .system
    private static let systemChinese = Locale.preferredLanguages.first?
        .split(whereSeparator: { $0 == "-" || $0 == "_" }).first?.lowercased() == "zh"
    static var usesChinese: Bool { current == .chinese || (current == .system && systemChinese) }
}

func bilingual(_ chinese: String, _ english: String) -> String {
    AppLanguage.usesChinese ? chinese : english
}

func local(_ chinese: String) -> String {
    AppLanguage.usesChinese ? chinese : (englishText[chinese] ?? chinese)
}

private let englishText = [
    "归窗": "Guichuang",
    "归窗 · ": "Guichuang · ",
    "关闭": "Off",
    "等待辅助功能授权": "Waiting for Accessibility access",
    "快捷键被占用，可在菜单中更换": "Shortcut in use. Choose another in the menu.",
    "程序坞点击仍由 DockMinimize 处理": "DockMinimize still handles Dock clicks",
    "程序坞点击暂不可用": "Dock clicks unavailable",
    "桌面快捷键已关闭": "Desktop shortcut off",
    "打开归窗…": "Open Guichuang…",
    "打开辅助功能设置…": "Open Accessibility Settings…",
    "恢复刚才的窗口": "Restore Previous Windows",
    "最小化当前桌面的窗口": "Minimize Windows on This Desktop",
    "桌面快捷键": "Desktop Shortcut",
    "桌面快捷键　": "Desktop Shortcut  ",
    "点击程序坞图标切换窗口": "Toggle Windows with Dock Clicks",
    "退出 DockMinimize 并接管图标点击": "Quit DockMinimize and Take Over Dock Clicks",
    "授权后退出 DockMinimize 并接管图标点击": "Quit DockMinimize and Take Over Dock Clicks After Approval",
    "在系统设置中允许登录启动…": "Allow Login Item in System Settings…",
    "登录时打开": "Open at Login",
    "退出归窗": "Quit Guichuang",
    "这个快捷键已被占用，原来的选择已保留。": "Shortcut already in use. Your previous shortcut is unchanged.",
    "无法更改登录项，请在系统设置中检查。": "Couldn’t update the login item. Check System Settings."
]
