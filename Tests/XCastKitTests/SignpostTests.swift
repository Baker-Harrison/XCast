import Testing
@testable import XCastKit

@Suite struct SignpostTests {
    @Test func measureReturnsBodyValueAndRethrows() {
        #expect(Signpost.measure("test") { 7 } == 7)
        struct Boom: Error {}
        #expect(throws: Boom.self) { try Signpost.measure("test") { throw Boom() } }
    }
}
