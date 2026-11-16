import AppKit
import Carbon.HIToolbox
import SwiftUI
import XCastKit

extension HotkeyPreset {
    var combo: HotKeyCombo? {
        let key = UInt32(kVK_ANSI_T)
        switch self {
        case .controlOptionT: return HotKeyCombo(keyCode: key, carbonModifiers: UInt32(controlKey | optionKey))
        case .commandShiftT: return HotKeyCombo(keyCode: key, carbonModifiers: UInt32(cmdKey | shiftKey))
        case .controlCommandT: return HotKeyCombo(keyCode: key, carbonModifiers: UInt32(controlKey | cmdKey))
        case .optionShiftT: return HotKeyCombo(keyCode: key, carbonModifiers: UInt32(optionKey | shiftKey))
        case .none: return nil
        }
    }
}
