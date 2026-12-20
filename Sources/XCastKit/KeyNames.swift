import AppKit
import Carbon.HIToolbox

public enum KeyNames {
    public static let special: [Int: String] = [
        kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫",
        kVK_Escape: "⎋", kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑",
        kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13",
        kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
    ]

    public static let functionKeyCodes: Set<Int> = Set(special.keys.filter { special[$0]?.hasPrefix("F") == true })

    public static func name(for keyCode: Int, asciiLayout: Bool = false) -> String {
        if let name = special[keyCode] { return name }
        if let character = character(for: keyCode, asciiLayout: asciiLayout), !character.isEmpty { return character.uppercased() }
        return "Key \(keyCode)"
    }

    public static func character(for keyCode: Int, asciiLayout: Bool = false) -> String? {
        let source = asciiLayout ? TISCopyCurrentASCIICapableKeyboardLayoutInputSource() : TISCopyCurrentKeyboardLayoutInputSource()
        guard let source = source?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> String? in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var deadKeys: UInt32 = 0
            var characters = [UniChar](repeating: 0, count: 4)
            var length = 0
            let status = UCKeyTranslate(layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, 4, &length, &characters)
            return status == noErr && length > 0 ? String(utf16CodeUnits: characters, count: length) : nil
        }
    }
}

public extension NSEvent.ModifierFlags {
    private static let cgPairs: [(NSEvent.ModifierFlags, CGEventFlags)] = [
        (.command, .maskCommand), (.option, .maskAlternate), (.control, .maskControl), (.shift, .maskShift)
    ]

    var cgEventFlags: CGEventFlags {
        Self.cgPairs.reduce([]) { contains($1.0) ? $0.union($1.1) : $0 }
    }

    init(cgEventFlags: CGEventFlags) {
        self = Self.cgPairs.reduce([]) { cgEventFlags.contains($1.1) ? $0.union($1.0) : $0 }
    }

    func symbols(includingFunction: Bool = false) -> String {
        (includingFunction && contains(.function) ? "fn" : "")
            + (contains(.control) ? "⌃" : "")
            + (contains(.option) ? "⌥" : "")
            + (contains(.shift) ? "⇧" : "")
            + (contains(.command) ? "⌘" : "")
    }
}
