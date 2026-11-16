import AppKit
import Carbon.HIToolbox
import Testing
@testable import XCastKit

@Suite struct KeyDisplayTests {
    @Test func modifierSymbolsFollowMacOrder() {
        #expect(NSEvent.ModifierFlags([.command, .shift, .control, .option]).symbols() == "⌃⌥⇧⌘")
    }

    @Test func functionPrefixIsOptIn() {
        let flags: NSEvent.ModifierFlags = [.function, .command]
        #expect(flags.symbols() == "⌘")
        #expect(flags.symbols(includingFunction: true) == "fn⌘")
    }

    @Test func specialKeysHaveGlyphs() {
        #expect(KeyNames.name(for: kVK_Escape) == "⎋")
        #expect(KeyNames.name(for: kVK_F5) == "F5")
    }

    @Test func comboDisplayJoinsModifiersAndKey() {
        let combo = HotKeyCombo(keyCode: UInt32(kVK_Space), carbonModifiers: UInt32(optionKey | cmdKey))
        #expect(combo.displayString == "⌥⌘Space")
        #expect(combo.modifierFlags == [.option, .command])
    }

    @Test func comboWithoutModifierIsRejectedUnlessFunctionKey() {
        #expect(KeyNames.functionKeyCodes.contains(kVK_F1))
        #expect(!KeyNames.functionKeyCodes.contains(kVK_ANSI_A))
    }
}
