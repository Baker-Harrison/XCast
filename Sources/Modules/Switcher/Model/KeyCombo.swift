import AppKit
import Carbon.HIToolbox
import XCastKit

struct KeyCombo: Codable, Hashable, Sendable {
    var keyCode: UInt16
    var modifiers: UInt

    static let unsetCode: UInt16 = 0xFFFF
    static let relevantModifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift, .function]
    static let unset = KeyCombo(keyCode: unsetCode, modifiers: 0)

    var isSet: Bool { keyCode != Self.unsetCode }
    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers).intersection(Self.relevantModifiers) }
    var display: String { isSet ? Self.modifierSymbols(flags) + KeyNames.name(for: Int(keyCode)) : "None" }

    static func modifierSymbols(_ flags: NSEvent.ModifierFlags) -> String { flags.symbols(includingFunction: true) }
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

    var cgEventFlags: CGEventFlags {
        var out: CGEventFlags = []
        if contains(.command) { out.insert(.maskCommand) }
        if contains(.option) { out.insert(.maskAlternate) }
        if contains(.control) { out.insert(.maskControl) }
        if contains(.shift) { out.insert(.maskShift) }
        if contains(.function) { out.insert(.maskSecondaryFn) }
        return out
    }
}
