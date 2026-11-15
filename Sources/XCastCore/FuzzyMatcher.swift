import Foundation

/// The result of matching a query against a candidate string.
public struct FuzzyMatch: Equatable {
    /// A score in `0...1`; higher is a better match.
    public let score: Double
    /// Character offsets (in `Character` units) of the candidate that matched.
    public let matchedIndices: [Int]

    public init(score: Double, matchedIndices: [Int]) {
        self.score = score
        self.matchedIndices = matchedIndices
    }
}

/// A small, fast fuzzy matcher tuned for launcher-style searches.
///
/// Ranking, from best to worst:
/// 1. exact match
/// 2. prefix match ("saf" → "Safari")
/// 3. substring starting at a word boundary ("code" → "Visual Studio Code")
/// 4. any substring
/// 5. subsequence, rewarding word starts and consecutive runs ("vsc" → "Visual Studio Code")
public enum FuzzyMatcher {

    /// A query lowercased and split once, so matching it against hundreds of candidates
    /// doesn't redo that work for each one.
    public struct Query {
        let isEmpty: Bool
        let chars: [Character]
        let compact: [Character]
        /// The same, as lowercase ASCII bytes, when the query is plain ASCII.
        let bytes: [UInt8]?
        let compactBytes: [UInt8]?

        public init(_ query: String) {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            isEmpty = trimmed.isEmpty
            chars = Array(trimmed).map { FuzzyMatcher.lower($0) }
            compact = chars.filter { !$0.isWhitespace }
            if trimmed.utf8.allSatisfy({ $0 < 0x80 }) {
                let b = trimmed.utf8.map(FuzzyMatcher.lowerASCII)
                bytes = b
                compactBytes = b.filter { $0 != 0x20 && $0 != 0x09 }
            } else {
                bytes = nil
                compactBytes = nil
            }
        }
    }

    public static func match(_ query: String, in candidate: String) -> FuzzyMatch? {
        match(Query(query), in: candidate)
    }

    public static func match(_ query: Query, in candidate: String) -> FuzzyMatch? {
        if query.isEmpty { return FuzzyMatch(score: 0, matchedIndices: []) }
        guard !candidate.isEmpty else { return nil }

        // Fast path: ASCII query and candidate, compared as bytes (one byte per Character).
        if let qb = query.bytes, let qc = query.compactBytes {
            let utf8 = candidate.utf8
            if utf8.allSatisfy({ $0 < 0x80 }) {
                let original = Array(utf8)
                let c = original.map(lowerASCII)
                // Every match needs the query's letters in order; most candidates fail here.
                guard !qc.isEmpty || qb.isEmpty, isSubsequence(qc, of: c) else { return nil }
                return score(q: qb, compact: qc, c: c, starts: asciiWordStarts(original))
            }
        }

        let original = Array(candidate)
        let c = original.map { lower($0) }
        guard !query.compact.isEmpty, isSubsequence(query.compact, of: c) else { return nil }
        return score(q: query.chars, compact: query.compact, c: c, starts: wordStarts(original))
    }

    private static func score<T: Equatable>(q: [T], compact: [T], c: [T], starts: [Bool]) -> FuzzyMatch? {
        let lengthRatio = min(1, Double(q.count) / Double(c.count))

        if q == c {
            return FuzzyMatch(score: 1, matchedIndices: Array(0..<c.count))
        }

        if let start = substringIndex(of: q, in: c, wordStarts: starts) {
            let indices = Array(start..<(start + q.count))
            let score: Double
            if start == 0 {
                score = 0.86 + 0.12 * lengthRatio
            } else if starts[start] {
                score = 0.72 + 0.12 * lengthRatio
            } else {
                score = 0.55 + 0.1 * lengthRatio
            }
            return FuzzyMatch(score: score, matchedIndices: indices)
        }

        // Subsequence match, ignoring whitespace in the query.
        guard !compact.isEmpty else { return nil }
        guard let indices = subsequence(compact, in: c, wordStarts: starts, preferWordStarts: true)
                ?? subsequence(compact, in: c, wordStarts: starts, preferWordStarts: false)
        else { return nil }

        var points = 0.0
        for (k, idx) in indices.enumerated() {
            if starts[idx] { points += 3 }
            if k > 0 && indices[k - 1] == idx - 1 { points += 2 }
        }
        if indices.first == 0 { points += 3 }
        let maxPoints = Double(indices.count) * 5 + 3
        let span = Double(indices[indices.count - 1] - indices[0] + 1)
        let density = Double(indices.count) / span
        let score = 0.12 + 0.4 * (points / maxPoints) * (0.5 + 0.5 * density)
        return FuzzyMatch(score: min(score, 0.54), matchedIndices: indices)
    }

    /// Best score among several candidate strings. The first candidate is the
    /// primary one; the others (keywords, aliases) are slightly discounted.
    public static func bestScore(_ query: String, candidates: [String]) -> Double? {
        bestScore(Query(query), candidates: candidates)
    }

    public static func bestScore(_ query: Query, candidates: [String]) -> Double? {
        var best: Double?
        for (i, candidate) in candidates.enumerated() {
            guard let m = match(query, in: candidate) else { continue }
            let s = i == 0 ? m.score : m.score * 0.92
            if best == nil || s > best! { best = s }
        }
        return best
    }

    // MARK: - Helpers

    static func lower(_ ch: Character) -> Character {
        ch.lowercased().first ?? ch
    }

    static func lowerASCII(_ b: UInt8) -> UInt8 {
        (b >= 0x41 && b <= 0x5A) ? b + 0x20 : b
    }

    private static func isSubsequence<T: Equatable>(_ q: [T], of c: [T]) -> Bool {
        var j = 0
        for x in c where j < q.count && x == q[j] { j += 1 }
        return j == q.count
    }

    /// `wordStarts` for ASCII bytes, with the same rules.
    static func asciiWordStarts(_ b: [UInt8]) -> [Bool] {
        func isLower(_ x: UInt8) -> Bool { x >= 0x61 && x <= 0x7A }
        func isUpper(_ x: UInt8) -> Bool { x >= 0x41 && x <= 0x5A }
        func isDigit(_ x: UInt8) -> Bool { x >= 0x30 && x <= 0x39 }
        var result = [Bool](repeating: false, count: b.count)
        for i in b.indices {
            if i == 0 { result[i] = true; continue }
            let prev = b[i - 1], cur = b[i]
            let prevAlnum = isLower(prev) || isUpper(prev) || isDigit(prev)
            let curAlnum = isLower(cur) || isUpper(cur) || isDigit(cur)
            if !prevAlnum && curAlnum {
                result[i] = true
            } else if isLower(prev) && isUpper(cur) {
                result[i] = true
            } else if (isLower(prev) || isUpper(prev)) && isDigit(cur) {
                result[i] = true
            }
        }
        return result
    }

    static func wordStarts(_ chars: [Character]) -> [Bool] {
        var result = [Bool](repeating: false, count: chars.count)
        for i in chars.indices {
            if i == 0 { result[i] = true; continue }
            let prev = chars[i - 1]
            let cur = chars[i]
            if !(prev.isLetter || prev.isNumber) && (cur.isLetter || cur.isNumber) {
                result[i] = true
            } else if prev.isLowercase && cur.isUppercase {
                result[i] = true // camelCase boundary
            } else if prev.isLetter && cur.isNumber {
                result[i] = true
            }
        }
        return result
    }

    private static func substringIndex<T: Equatable>(of q: [T], in c: [T], wordStarts: [Bool]) -> Int? {
        guard !q.isEmpty, q.count <= c.count else { return nil }
        var firstHit: Int?
        var i = 0
        while i <= c.count - q.count {
            if c[i] == q[0] {
                var k = 1
                while k < q.count && c[i + k] == q[k] { k += 1 }
                if k == q.count {
                    if wordStarts[i] { return i }
                    if firstHit == nil { firstHit = i }
                }
            }
            i += 1
        }
        return firstHit
    }

    private static func subsequence<T: Equatable>(_ q: [T], in c: [T], wordStarts: [Bool], preferWordStarts: Bool) -> [Int]? {
        var indices: [Int] = []
        indices.reserveCapacity(q.count)
        var pos = 0
        for qc in q {
            guard pos < c.count else { return nil }
            var chosen: Int?
            // Continuing a run is always best.
            if let last = indices.last, last + 1 < c.count, c[last + 1] == qc, pos == last + 1 {
                chosen = last + 1
            }
            if chosen == nil && preferWordStarts {
                var j = pos
                while j < c.count {
                    if c[j] == qc && wordStarts[j] { chosen = j; break }
                    j += 1
                }
            }
            if chosen == nil {
                var j = pos
                while j < c.count {
                    if c[j] == qc { chosen = j; break }
                    j += 1
                }
            }
            guard let found = chosen else { return nil }
            indices.append(found)
            pos = found + 1
        }
        return indices
    }
}
