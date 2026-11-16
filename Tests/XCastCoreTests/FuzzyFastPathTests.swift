import XCTest
@testable import XCastCore

/// The ASCII fast path must rank exactly like the Character path it replaces.
@MainActor
final class FuzzyFastPathTests: XCTestCase {
    func testASCIIWordStartsMatchCharacterRules() {
        for s in ["Visual Studio Code", "GitHub Desktop", "iTerm2", "Xcode 16", "file_name-v2.txt", "camelCaseWord", "A", "  lead", "ABCdef", "x86_64"] {
            XCTAssertEqual(FuzzyMatcher.asciiWordStarts(Array(s.utf8)), FuzzyMatcher.wordStarts(Array(s)), s)
        }
    }

    func testPreparedQueryMatchesStringQuery() {
        let candidates = ["Visual Studio Code", "System Settings", "Safari", "GitHub Desktop", "Café Menu", "Ünïcode App"]
        for q in ["vsc", "system set", "saf", "gh", "cafe", "uni", "zzz", "  code "] {
            let prepared = FuzzyMatcher.Query(q)
            for c in candidates {
                XCTAssertEqual(FuzzyMatcher.match(prepared, in: c), FuzzyMatcher.match(q, in: c), "\(q) in \(c)")
            }
        }
    }

    func testRankingExamples() {
        XCTAssertEqual(FuzzyMatcher.match("safari", in: "Safari")?.score, 1)
        XCTAssertEqual(FuzzyMatcher.match("vsc", in: "Visual Studio Code")?.matchedIndices, [0, 7, 14])
        XCTAssertNil(FuzzyMatcher.match("xyz", in: "Safari"))
        let prefix = FuzzyMatcher.match("sys", in: "System Settings")!.score
        let inner = FuzzyMatcher.match("set", in: "System Settings")!.score
        XCTAssertGreaterThan(prefix, inner)
    }
}
