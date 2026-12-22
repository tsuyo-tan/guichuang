import Foundation

struct Preferences: Equatable {
    var shortcut: DesktopShortcut = .commandD
    var clickEnabled = true
    var frontOnly = false
    var refocus = true
    var language = AppLanguage.system
    var excluded = Set<String>()

    // Take the original app’s list only once. An explicitly empty list is meaningful.
    static func load(from defaults: UserDefaults, legacy: UserDefaults?) -> Preferences {
        var values = Preferences()
        values.shortcut = DesktopShortcut(rawValue: defaults.string(forKey: "shortcut") ?? "") ?? .commandD
        values.clickEnabled = defaults.object(forKey: "dockClick") as? Bool ?? true
        values.frontOnly = defaults.bool(forKey: "frontOnly")
        values.refocus = defaults.object(forKey: "refocus") as? Bool ?? true
        values.language = AppLanguage(rawValue: defaults.string(forKey: "language") ?? "") ?? .system
        if let own = defaults.stringArray(forKey: "excluded") {
            values.excluded = Set(own)
        } else {
            values.excluded = Set(legacy?.stringArray(forKey: "blacklistedBundleIDs") ?? [])
            defaults.set(values.excluded.sorted(), forKey: "excluded")
        }
        return values
    }

    func save(to defaults: UserDefaults) {
        defaults.set(shortcut.rawValue, forKey: "shortcut")
        defaults.set(clickEnabled, forKey: "dockClick")
        defaults.set(frontOnly, forKey: "frontOnly")
        defaults.set(refocus, forKey: "refocus")
        defaults.set(language.rawValue, forKey: "language")
        defaults.set(excluded.sorted(), forKey: "excluded")
    }

    var shortcutChoices: [DesktopShortcut] {
        var options = DesktopShortcut.allCases
        if !options.contains(shortcut) { options.insert(shortcut, at: options.count - 1) }
        return options
    }
}

struct PanelState: Equatable {
    enum Login { case off, on, approval }
    enum Health { case permission, conflict, unavailable, paused, working }
    var preferences = Preferences()
    var trusted = false
    var registered = false
    var monitoring = false
    var originalRunning = false
    var pendingSwitch = false
    var login = Login.off

    var health: Health {
        if !trusted { return .permission }
        if preferences.shortcut != .off && !registered { return .conflict }
        if preferences.clickEnabled && (originalRunning || !monitoring) { return .unavailable }
        if preferences.shortcut == .off && !preferences.clickEnabled { return .paused }
        return .working
    }
}

enum SettingsAction {
    case requestAccess, toggleLogin, takeOver
    case shortcut(DesktopShortcut), recording(Bool)
    case dock(Bool), frontOnly(Bool), refocus(Bool)
    case language(AppLanguage), exclusions(Set<String>)
}
