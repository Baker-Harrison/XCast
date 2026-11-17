import XCTest
@testable import XCastCore

final class ClipboardByteCapTests: XCTestCase {
    func testOldestUnpinnedEntriesDropWhenTotalBytesExceedCap() {
        var history = ClipboardHistory(limit: 300)
        let big = String(repeating: "a", count: 190_000)
        for i in 0..<120 { history.add(big + String(i)) }
        let total = history.entries.reduce(0) { $0 + $1.text.utf8.count }
        XCTAssertLessThanOrEqual(total, ClipboardHistory.maxTotalBytes)
        XCTAssertTrue(history.entries.first?.text.hasSuffix("119") == true)
    }

    func testPinnedEntriesSurviveTheCap() {
        var history = ClipboardHistory(limit: 300)
        history.add("keep me")
        history.togglePin(id: history.entries[0].id)
        let big = String(repeating: "b", count: 190_000)
        for i in 0..<120 { history.add(big + String(i)) }
        XCTAssertTrue(history.entries.contains { $0.text == "keep me" })
    }
}
