import XCTest
@testable import XCastCore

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

    func testWeightedScoresAndWordFiltering() {
        let fields = ["System Settings", "settings", "Café", "Preferences"]
        for input in ["", "sys", "settings", "café", "missing", "System Settings", "preferences  sys", "sys missing"] {
            let query = FuzzyMatcher.Query(input)
            let expected = fields.enumerated().compactMap { index, field in
                FuzzyMatcher.match(query, in: field).map { $0.score * (index == 0 ? 1 : 0.92) }
            }.max()
            XCTAssertEqual(FuzzyMatcher.bestScore(query, candidates: fields), expected)
            XCTAssertEqual(FuzzyMatcher.bestScore(query, title: fields[0], keywords: Array(fields.dropFirst())), expected)
            let allFound = input.split(separator: " ").allSatisfy { word in
                fields.contains { FuzzyMatcher.match(String(word), in: $0) != nil }
            }
            XCTAssertEqual(FuzzyMatcher.WordQuery(input).score(candidates: fields), allFound ? expected ?? 0 : nil)
        }
        XCTAssertNil(FuzzyMatcher.bestScore("sys", candidates: []))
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
