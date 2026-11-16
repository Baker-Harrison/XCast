import XCastKit
import AppKit
import Carbon.HIToolbox

enum KeyCode: Sendable {
    static let tab: UInt16 = UInt16(kVK_Tab)
    static let grave: UInt16 = UInt16(kVK_ANSI_Grave)
    static let escape: UInt16 = UInt16(kVK_Escape)
    static let space: UInt16 = UInt16(kVK_Space)
    static let returnKey: UInt16 = UInt16(kVK_Return)
    static let enter: UInt16 = UInt16(kVK_ANSI_KeypadEnter)
    static let delete: UInt16 = UInt16(kVK_Delete)
    static let left: UInt16 = UInt16(kVK_LeftArrow)
    static let right: UInt16 = UInt16(kVK_RightArrow)
    static let up: UInt16 = UInt16(kVK_UpArrow)
    static let down: UInt16 = UInt16(kVK_DownArrow)
    static let w: UInt16 = UInt16(kVK_ANSI_W)
    static let m: UInt16 = UInt16(kVK_ANSI_M)
    static let f: UInt16 = UInt16(kVK_ANSI_F)
    static let h: UInt16 = UInt16(kVK_ANSI_H)
    static let j: UInt16 = UInt16(kVK_ANSI_J)
    static let k: UInt16 = UInt16(kVK_ANSI_K)
    static let l: UInt16 = UInt16(kVK_ANSI_L)
    static let q: UInt16 = UInt16(kVK_ANSI_Q)
    static let s: UInt16 = UInt16(kVK_ANSI_S)
    static let none: UInt16 = 0xFFFF
}

struct KeyCombo: Codable, Hashable, Sendable {
    var keyCode: UInt16
    var modifiers: UInt

    static let relevantModifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift, .function]
    static let unset = KeyCombo(keyCode: KeyCode.none, modifiers: 0)

    var isSet: Bool { keyCode != KeyCode.none }
    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers).intersection(Self.relevantModifiers) }

    var display: String {
        guard isSet else { return "None" }
        return Self.modifierSymbols(flags) + Self.keyName(keyCode)
    }

    static func modifierSymbols(_ flags: NSEvent.ModifierFlags) -> String { flags.symbols(includingFunction: true) }

    static func keyName(_ keyCode: UInt16) -> String { KeyNames.name(for: Int(keyCode)) }

    static var specialKeys: [Int: String] { KeyNames.special }
}

extension NSEvent.ModifierFlags {
    init(cgFlags: CGEventFlags) {
        var f: NSEvent.ModifierFlags = []
        if cgFlags.contains(.maskCommand) { f.insert(.command) }
        if cgFlags.contains(.maskAlternate) { f.insert(.option) }
        if cgFlags.contains(.maskControl) { f.insert(.control) }
        if cgFlags.contains(.maskShift) { f.insert(.shift) }
        if cgFlags.contains(.maskSecondaryFn) { f.insert(.function) }
        self = f
    }
}
