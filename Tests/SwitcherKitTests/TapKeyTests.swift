import AppKit
import Testing
@testable import SwitcherKit

@MainActor
struct TapKeyTests {
    @Test func searchTypingReadsCharactersOnTheMainThread() {
        #expect(TapKey(type: .keyDown, keyCode: 0, flags: []).charactersIgnoringModifiers == "a")
        #expect(TapKey(type: .keyDown, keyCode: 0, flags: .maskShift).charactersIgnoringModifiers == "A")
        #expect(TapKey(type: .keyDown, keyCode: 0, flags: [.maskCommand, .maskAlternate]).charactersIgnoringModifiers == "a")
    }
}
