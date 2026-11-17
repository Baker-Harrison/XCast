import Foundation
import Testing
@testable import XCastKit

@Suite struct BlockingOnMainTests {
    @Test func returnsFallbackWhenMainIsBusy() async {
        DispatchQueue.main.async { Thread.sleep(forTimeInterval: 0.4) }
        let value = await Task.detached {
            MainThread.blockingOnMain(timeout: 0.05, fallback: false) { true }
        }.value
        #expect(value == false)
    }

    @Test func returnsResultWhenMainIsFree() async {
        try? await Task.sleep(for: .milliseconds(500))
        let value = await Task.detached {
            MainThread.blockingOnMain(timeout: 2, fallback: false) { true }
        }.value
        #expect(value == true)
    }
}
