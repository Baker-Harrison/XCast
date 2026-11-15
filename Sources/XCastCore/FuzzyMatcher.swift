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

    public static func match(_ query: String, in candidate: String) -> FuzzyMatch? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return FuzzyMatch(score: 0, matchedIndices: []) }

        let original = Array(candidate)
        guard !original.isEmpty else { return nil }
        let c = original.map { lower($0) }
        let q = Array(trimmed).map { lower($0) }
        let starts = wordStarts(original)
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
        let compact = q.filter { !$0.isWhitespace }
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
        var best: Double?
        for (i, candidate) in candidates.enumerated() {
            guard let m = match(query, in: candidate) else { continue }
            let s = i == 0 ? m.score : m.score * 0.92
            if best == nil || s > best! { best = s }
        }
        return best
    }

    // MARK: - Helpers

    private static func lower(_ ch: Character) -> Character {
        ch.lowercased().first ?? ch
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

    private static func substringIndex(of q: [Character], in c: [Character], wordStarts: [Bool]) -> Int? {
        guard q.count <= c.count else { return nil }
        var firstHit: Int?
        var i = 0
        while i <= c.count - q.count {
            if c[i] == q[0] && Array(c[i..<(i + q.count)]) == q {
                if wordStarts[i] { return i }
                if firstHit == nil { firstHit = i }
            }
            i += 1
        }
        return firstHit
    }

    private static func subsequence(_ q: [Character], in c: [Character], wordStarts: [Bool], preferWordStarts: Bool) -> [Int]? {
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
