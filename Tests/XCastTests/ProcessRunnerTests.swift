import XCTest
@testable import XCast

@MainActor
final class ProcessRunnerTests: XCTestCase {
    private func run(_ commandLine: [String], timeout: TimeInterval) async -> ProcessRunner.Output {
        await withCheckedContinuation { continuation in
            ProcessRunner.run(commandLine, timeout: timeout) { continuation.resume(returning: $0) }
        }
    }

    func testCapturesOutputAndStatus() async {
        let output = await run(["/bin/echo", "hello"], timeout: 10)
        XCTAssertTrue(output.succeeded)
        XCTAssertFalse(output.timedOut)
        XCTAssertEqual(output.output.trimmingCharacters(in: .whitespacesAndNewlines), "hello")
    }

    func testHungProcessIsTerminatedAndReportedAsTimedOut() async {
        let output = await run(["/bin/sleep", "30"], timeout: 0.3)
        XCTAssertTrue(output.timedOut)
        XCTAssertFalse(output.succeeded)
    }

    func testFailingProcessIsNotReportedAsTimedOut() async {
        let output = await run(["/usr/bin/false"], timeout: 10)
        XCTAssertFalse(output.succeeded)
        XCTAssertFalse(output.timedOut)
    }
}
