import Foundation
import Testing
@testable import XCastKit

@Suite(.serialized)
struct BlockingOnMainTests {
    @Test func returnsFallbackWhenMainIsBusy() async {
        let value: Bool = await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                let finished = DispatchSemaphore(value: 0)
                DispatchQueue.global(qos: .userInitiated).async {
                    let result = MainThread.blockingOnMain(timeout: 0.05, fallback: false) { true }
                    finished.signal()
                    continuation.resume(returning: result)
                }
                _ = finished.wait(timeout: .now() + 5)
            }
        }
        #expect(value == false)
    }

    @MainActor
    @Test func returnsResultWhenMainIsFree() async {
        let value = await Task.detached {
            MainThread.blockingOnMain(timeout: 10, fallback: false) { true }
        }.value
        #expect(value == true)
    }
}
