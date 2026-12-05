import XCTest
import AppKit
import Carbon.HIToolbox
@testable import SwitcherKit

@MainActor
final class TapGateTests: XCTestCase {
    private func gate() -> TapGate {
        let g = TapGate()
        var sc = ShortcutConfig()
        sc.holdModifiers = NSEvent.ModifierFlags.option.rawValue
        sc.nextKey = KeyCombo(keyCode: UInt16(kVK_Tab), modifiers: 0)
        g.setTriggers([sc])
        return g
    }

    func testOrdinaryTypingStaysOffTheMainThread() {
        let g = gate()
        XCTAssertFalse(g.needsMain(type: .keyDown, keyCode: 0, flags: []))
        XCTAssertFalse(g.needsMain(type: .keyDown, keyCode: UInt16(kVK_Tab), flags: []))
        XCTAssertFalse(g.needsMain(type: .keyUp, keyCode: 0, flags: []))
        XCTAssertFalse(g.needsMain(type: .flagsChanged, keyCode: 58, flags: .maskAlternate))
    }

    func testTriggerGoesToMainThread() {
        XCTAssertTrue(gate().needsMain(type: .keyDown, keyCode: UInt16(kVK_Tab), flags: .maskAlternate))
        XCTAssertTrue(gate().needsMain(type: .keyDown, keyCode: UInt16(kVK_Tab), flags: [.maskAlternate, .maskShift]))
    }

    func testConsumedKeyUpAndActiveState() {
        let g = gate()
        g.record(type: .keyDown, keyCode: UInt16(kVK_Tab), consumed: true)
        XCTAssertTrue(g.needsMain(type: .keyUp, keyCode: UInt16(kVK_Tab), flags: []))
        g.record(type: .keyUp, keyCode: UInt16(kVK_Tab), consumed: true)
        XCTAssertFalse(g.needsMain(type: .keyUp, keyCode: UInt16(kVK_Tab), flags: []))
        g.setActive(true)
        XCTAssertTrue(g.needsMain(type: .keyDown, keyCode: 0, flags: []))
        XCTAssertTrue(g.needsMain(type: .flagsChanged, keyCode: 58, flags: []))
        g.setPaused(true)
        XCTAssertFalse(g.needsMain(type: .keyDown, keyCode: 0, flags: []))
    }
}
