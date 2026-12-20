import Foundation
import Testing
@testable import XCastKit

struct SubprocessTests {
    @Test func deadlineIncludesInheritedOutput() throws {
        let output = try Subprocess.capture("/bin/sh", arguments: ["-c", "sleep 1 & exit 0"], timeout: 0.1)
        #expect(output.timedOut)
        #expect(output.status != 0)
    }

    @Test func capturesOnlyStandardOutputByDefault() throws {
        let output = try Subprocess.capture("/bin/sh", arguments: ["-c", "printf out; printf err >&2; exit 7"], timeout: 5)
        #expect(output.status == 7)
        #expect(!output.timedOut)
        #expect(String(decoding: output.data, as: UTF8.self) == "out")
    }

    @Test func mergesAndCapsOutputWithoutBlockingTheChild() throws {
        let output = try Subprocess.capture("/bin/sh", arguments: ["-c", "printf out; printf err >&2"], timeout: 5,
                                            mergeStandardError: true, outputLimit: 5)
        #expect(output.status == 0)
        #expect(String(decoding: output.data, as: UTF8.self) == "outer")
    }
}
