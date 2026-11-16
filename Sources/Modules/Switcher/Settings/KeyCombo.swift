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

    static func modifierSymbols(_ flags: NSEvent.ModifierFlags) -> String {
        var s = ""
        if flags.contains(.function) { s += "fn" }
        if flags.contains(.control) { s += "⌃" }
        if flags.contains(.option) { s += "⌥" }
        if flags.contains(.shift) { s += "⇧" }
        if flags.contains(.command) { s += "⌘" }
        return s
    }

    static let specialKeys: [Int: String] = [
        kVK_Tab: "⇥", kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Escape: "⎋", kVK_Space: "Space",
        kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑",
        kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13",
        kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
    ]

    static func keyName(_ keyCode: UInt16) -> String {
        if let s = specialKeys[Int(keyCode)] { return s }
        if let c = character(for: keyCode), !c.isEmpty { return c.uppercased() }
        return "#\(keyCode)"
    }

    /// Translates a virtual key code using the current keyboard layout.
    static func character(for keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> String? in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var deadKeys: UInt32 = 0
            var chars = [UniChar](repeating: 0, count: 4)
            var len = 0
            let status = UCKeyTranslate(layout, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, 4, &len, &chars)
            return status == noErr ? String(utf16CodeUnits: chars, count: len) : nil
        }
    }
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
