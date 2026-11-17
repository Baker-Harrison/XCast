import XCTest
@testable import XCastCore

final class PercentagePhraseTests: XCTestCase {
    func testPercentOf() {
        XCTAssertEqual(Calculator.evaluate("20% of 80")?.value, 16)
    }

    func testPercentOff() {
        XCTAssertEqual(Calculator.evaluate("25% off 200")?.value, 150)
    }

    func testPercentOn() {
        XCTAssertEqual(Calculator.evaluate("10% on 50")?.value, 55)
    }

    func testBaseMayBeAnExpression() {
        XCTAssertEqual(Calculator.evaluate("50% of 2*100")?.value, 100)
    }

    func testPlainPercentStillWorks() {
        XCTAssertEqual(Calculator.evaluate("50% * 8")?.value, 4)
    }

    func testPhraseWithoutNumbersIsIgnored() {
        XCTAssertNil(Calculator.evaluate("% of apples"))
    }
}

final class ClipboardIgnoreListTests: XCTestCase {
    func testMatchesCaseInsensitivelyAcrossCommasAndNewlines() {
        let list = ClipboardIgnoreList(parsing: " Keychain Access ,terminal\nSafari ")
        XCTAssertTrue(list.ignores(appNamed: "keychain access"))
        XCTAssertTrue(list.ignores(appNamed: "Terminal"))
        XCTAssertTrue(list.ignores(appNamed: "Safari"))
        XCTAssertFalse(list.ignores(appNamed: "Notes"))
    }

    func testEmptyListAndMissingAppIgnoreNothing() {
        XCTAssertFalse(ClipboardIgnoreList(parsing: "").ignores(appNamed: "Notes"))
        XCTAssertFalse(ClipboardIgnoreList(parsing: "Notes").ignores(appNamed: nil))
    }
}

final class ClipboardImageHistoryTests: XCTestCase {
    func testImageEntriesDedupeByFileAndMoveToFront() {
        var history = ClipboardHistory()
        history.addImage(fileName: "a.png", summary: "Image 1×1")
        history.add("text")
        history.addImage(fileName: "a.png", summary: "Image 1×1")
        XCTAssertEqual(history.entries.count, 2)
        XCTAssertEqual(history.entries.first?.imageFileName, "a.png")
    }

    func testReferencedImageFilesListsOnlyImageEntries() {
        var history = ClipboardHistory()
        history.add("text")
        history.addImage(fileName: "a.png", summary: "Image 1×1")
        history.addImage(fileName: "b.png", summary: "Image 2×2")
        history.remove(id: history.entries.first!.id)
        XCTAssertEqual(history.referencedImageFiles, ["a.png"])
    }

    func testImageEntriesSurviveEncodingAndLegacyEntriesDecode() throws {
        var history = ClipboardHistory()
        history.addImage(fileName: "a.png", summary: "Image 1×1")
        let decoded = try JSONDecoder().decode(ClipboardHistory.self, from: JSONEncoder().encode(history))
        XCTAssertEqual(decoded, history)

        let legacy = #"{"id":"00000000-0000-0000-0000-000000000001","text":"old","date":0,"isPinned":false}"#
        let entry = try JSONDecoder().decode(ClipboardEntry.self, from: Data(legacy.utf8))
        XCTAssertFalse(entry.isImage)
    }

    func testImageEntriesAreSearchableBySummary() {
        var history = ClipboardHistory()
        history.addImage(fileName: "a.png", summary: "Image 640×480")
        XCTAssertEqual(history.search("640").count, 1)
    }
}
