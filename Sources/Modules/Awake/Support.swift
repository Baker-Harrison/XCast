import AppKit
import Carbon.HIToolbox
import UserNotifications
import XCastKit

/// The global shortcut that starts or ends a session.
enum AwakeHotKey {
    static let combo = HotKeyCombo(keyCode: UInt32(kVK_ANSI_A), carbonModifiers: UInt32(cmdKey | optionKey | controlKey))
    static var displayString: String { combo.displayString }
}
