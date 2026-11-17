import XCTest
@testable import MonitorKit

final class SamplePlanIdleTests: XCTestCase {
    func testNothingVisibleMeansNothingToSample() {
        XCTAssertFalse(makeSamplePlan(SampleContext(labelVisible: false)).needsSample)
        XCTAssertFalse(makeSamplePlan(SampleContext(labelVisible: true, metrics: [])).needsSample)
    }

    func testVisibleMetricRequiresSampling() {
        XCTAssertTrue(makeSamplePlan(SampleContext(labelVisible: true, metrics: [.cpu])).needsSample)
    }
}
