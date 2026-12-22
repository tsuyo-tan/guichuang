import Carbon.HIToolbox
import Foundation

enum LaunchContext {
    static func isBackground(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let event else { return false }
        let source = event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue
        return [keyAELaunchedAsLogInItem, keyAELaunchedAsServiceItem].contains {
            source == $0 || event.paramDescriptor(forKeyword: $0) != nil
        }
    }
}
