import XCTest
@testable import XCast

final class AppIndexTests: XCTestCase {
    func testRescanReusesKnownEntriesAndKeepsOrder() {
        let first = AppIndex.scan()
        XCTAssertFalse(first.isEmpty)
        let known = Dictionary(first.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        XCTAssertEqual(AppIndex.scan(known: known), first)
    }
}
