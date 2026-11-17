import XCTest
@testable import XCast

@MainActor
final class ResultRowEqualityTests: XCTestCase {
    private func item(_ title: String, accessory: String? = nil) -> ResultItem {
        ResultItem(id: "a", title: title, icon: .text("x"), accessory: accessory, actions: [])
    }

    func testRowsWithSameVisibleContentAreEqual() {
        XCTAssertEqual(ResultRow(item: item("A"), isSelected: false), ResultRow(item: item("A"), isSelected: false))
    }

    func testVisibleChangesBreakEquality() {
        XCTAssertNotEqual(ResultRow(item: item("A"), isSelected: false), ResultRow(item: item("A"), isSelected: true))
        XCTAssertNotEqual(ResultRow(item: item("A"), isSelected: false), ResultRow(item: item("B"), isSelected: false))
        XCTAssertNotEqual(ResultRow(item: item("A", accessory: "1"), isSelected: false),
                          ResultRow(item: item("A", accessory: "2"), isSelected: false))
    }
}

@MainActor
final class ResultRowAccessibilityTests: XCTestCase {
    func testDescriptionJoinsTitleSubtitleAndAccessorySkippingEmptyParts() {
        let item = ResultItem(id: "a", title: "Safari", subtitle: "Application", icon: .symbol("safari", .blue),
                              accessory: "", actions: [])
        XCTAssertEqual(ResultRow(item: item, isSelected: false).accessibilityDescription, "Safari, Application")
    }
}
