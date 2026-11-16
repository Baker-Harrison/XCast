import XCTest
@testable import AwakeKit

@MainActor
final class DurationParsingTests: XCTestCase {
    private func parse(_ s: String) -> TimeInterval? { AwakeModule.parseDuration(s) }

    func testUnits() {
        XCTAssertEqual(parse("awake 2h"), 7200)
        XCTAssertEqual(parse("awake 90"), 5400)          // minutes by default
        XCTAssertEqual(parse("awake 45 min"), 2700)
        XCTAssertEqual(parse("caffeinate 30s"), 30)
        XCTAssertEqual(parse("Keep Awake for 1.5 hours"), 5400)
        XCTAssertEqual(parse("coffee 10m"), 600)
    }

    func testRejects() {
        XCTAssertNil(parse("awake"))
        XCTAssertNil(parse("awake 0"))
        XCTAssertNil(parse("awake 2 days"))
        XCTAssertNil(parse("awake 200h"))                 // over a week
        XCTAssertNil(parse("2h"))
        XCTAssertNil(parse("awakeness 2h"))
    }
}
