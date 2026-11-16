import XCTest
import AppKit
@testable import SwitcherKit

/// The keyboard tap's thread only sends keys to the main thread when they could matter.
@MainActor
final class TapGateTests: XCTestCase {
    private func gate() -> TapGate {
        let g = TapGate()
        var sc = ShortcutConfig()
        sc.holdModifiers = NSEvent.ModifierFlags.option.rawValue
        sc.nextKey = KeyCombo(keyCode: KeyCode.tab, modifiers: 0)
        g.setTriggers([sc])
        return g
    }

    func testOrdinaryTypingStaysOffTheMainThread() {
        let g = gate()
        XCTAssertFalse(g.needsMain(type: .keyDown, keyCode: 0, flags: []))           // "a"
        XCTAssertFalse(g.needsMain(type: .keyDown, keyCode: KeyCode.tab, flags: [])) // plain Tab
        XCTAssertFalse(g.needsMain(type: .keyUp, keyCode: 0, flags: []))
        XCTAssertFalse(g.needsMain(type: .flagsChanged, keyCode: 58, flags: .maskAlternate))
    }

    func testTriggerGoesToMainThread() {
        XCTAssertTrue(gate().needsMain(type: .keyDown, keyCode: KeyCode.tab, flags: .maskAlternate))
        XCTAssertTrue(gate().needsMain(type: .keyDown, keyCode: KeyCode.tab, flags: [.maskAlternate, .maskShift]))
    }

    func testConsumedKeyUpAndActiveState() {
        let g = gate()
        g.record(type: .keyDown, keyCode: KeyCode.tab, consumed: true)
        XCTAssertTrue(g.needsMain(type: .keyUp, keyCode: KeyCode.tab, flags: []))
        g.record(type: .keyUp, keyCode: KeyCode.tab, consumed: true)
        XCTAssertFalse(g.needsMain(type: .keyUp, keyCode: KeyCode.tab, flags: []))
        g.setActive(true)
        XCTAssertTrue(g.needsMain(type: .keyDown, keyCode: 0, flags: []))
        XCTAssertTrue(g.needsMain(type: .flagsChanged, keyCode: 58, flags: []))
        g.setPaused(true)
        XCTAssertFalse(g.needsMain(type: .keyDown, keyCode: 0, flags: []))
    }
}
