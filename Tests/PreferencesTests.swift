import Foundation
import Carbon.HIToolbox

@main
struct PreferencesTests {
    static func main() {
        let event = NSAppleEventDescriptor(eventClass: kCoreEventClass, eventID: kAEOpenApplication,
                                           targetDescriptor: nil, returnID: -1, transactionID: 0)
        precondition(!LaunchContext.isBackground(nil) && !LaunchContext.isBackground(event))
        event.setParam(NSAppleEventDescriptor(enumCode: keyAELaunchedAsLogInItem), forKeyword: keyAEPropData)
        precondition(LaunchContext.isBackground(event))
        event.removeParamDescriptor(withKeyword: keyAEPropData)
        event.setParam(NSAppleEventDescriptor(boolean: true), forKeyword: keyAELaunchedAsServiceItem)
        precondition(LaunchContext.isBackground(event))
        let suite = "org.guichuang.tests." + UUID().uuidString
        let own = UserDefaults(suiteName: suite)!
        let legacy = UserDefaults(suiteName: suite + ".legacy")!
        defer {
            own.removePersistentDomain(forName: suite)
            legacy.removePersistentDomain(forName: suite + ".legacy")
        }
        precondition(Preferences.load(from: own, legacy: nil) == Preferences())
        own.removeObject(forKey: "excluded")
        legacy.set(["example.one", "example.two", "example.one"], forKey: "blacklistedBundleIDs")
        own.set("shiftOptionCommandD", forKey: "shortcut")
        own.set(false, forKey: "dockClick")
        var prefs = Preferences.load(from: own, legacy: legacy)
        precondition(prefs.excluded == ["example.one", "example.two"])
        precondition(!prefs.clickEnabled && prefs.shortcut == .shiftOptionCommandD)
        legacy.set(["example.three"], forKey: "blacklistedBundleIDs")
        precondition(Preferences.load(from: own, legacy: legacy) == prefs)
        prefs.excluded = []
        prefs.shortcut = DesktopShortcut(keyCode: UInt32(kVK_ANSI_E), modifiers: UInt32(cmdKey | optionKey))!
        prefs.language = .english
        prefs.frontOnly = true
        prefs.refocus = false
        prefs.save(to: own)
        precondition(Preferences.load(from: own, legacy: legacy) == prefs)
        precondition(prefs.shortcutChoices.contains(prefs.shortcut) && prefs.shortcutChoices.last == .off)
        precondition(legacy.stringArray(forKey: "blacklistedBundleIDs") == ["example.three"])
        own.set("invalid", forKey: "shortcut")
        precondition(Preferences.load(from: own, legacy: legacy).shortcut == .commandD)
        AppLanguage.current = .english
        precondition(local("归窗") == "Guichuang" && DesktopShortcut.off.label == "Off")
        AppLanguage.current = .chinese
        precondition(local("归窗") == "归窗" && DesktopShortcut.off.label == "关闭")

        var state = PanelState()
        precondition(state.health == .permission)
        state.trusted = true
        precondition(state.health == .conflict)
        state.registered = true
        precondition(state.health == .unavailable)
        state.monitoring = true
        precondition(state.health == .working)
        state.originalRunning = true
        precondition(state.health == .unavailable)
        state.preferences.clickEnabled = false
        precondition(state.health == .working)
        state.preferences.shortcut = .off
        precondition(state.health == .paused)
        print("PreferencesTests passed (launch events, migration, custom shortcut, language, live status)")
    }
}
