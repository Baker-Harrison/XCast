import XCTest
@testable import MonitorKit

final class SMCSensorDecodingTests: XCTestCase {
    func testUnsigned32BitSensorValuePreservesBigEndianByteOrder() {
        XCTAssertEqual(SMC.decode(type: "ui32", size: 4, bytes: [0x81, 0x23, 0x45, 0x67]), Double(0x8123_4567))
    }

    func testUnsigned32BitSensorValueRejectsShortInput() {
        XCTAssertNil(SMC.decode(type: "ui32", size: 3, bytes: [1, 2, 3, 4]))
        XCTAssertNil(SMC.decode(type: "ui32", size: 4, bytes: [1, 2, 3]))
    }
}
