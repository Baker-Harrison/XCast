import XCTest
@testable import CaptureKit

@MainActor
final class CaptureGridTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func date(_ s: String) -> Date {
        let f = ISO8601DateFormatter()
        return f.date(from: s)!
    }

    func testSections() {
        let now = date("2026-11-15T18:00:00Z")
        XCTAssertEqual(CaptureModule.sectionTitle(date("2026-11-15T08:00:00Z"), now: now, cal: cal), "Today")
        XCTAssertEqual(CaptureModule.sectionTitle(date("2026-11-14T23:00:00Z"), now: now, cal: cal), "Yesterday")
        XCTAssertEqual(CaptureModule.sectionTitle(date("2026-11-10T12:00:00Z"), now: now, cal: cal), "Previous 7 Days")
        XCTAssertNotEqual(CaptureModule.sectionTitle(date("2026-10-02T12:00:00Z"), now: now, cal: cal), "Previous 7 Days")
    }

    func testTileTitleNamesTheDayOnlyWhenNeeded() {
        let now = date("2026-11-15T18:00:00Z")
        XCTAssertFalse(CaptureModule.tileTime(date("2026-11-15T08:00:00Z"), now: now, cal: cal).contains(","))
        XCTAssertTrue(CaptureModule.tileTime(date("2026-11-10T08:00:00Z"), now: now, cal: cal).contains(","))
    }
}
