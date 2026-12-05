import Foundation

public struct FuzzyMatch: Equatable {
    public let score: Double
    public let matchedIndices: [Int]

    public init(score: Double, matchedIndices: [Int]) {
        self.score = score
        self.matchedIndices = matchedIndices
    }
}

public enum FuzzyMatcher {

    public struct Query {
        let isEmpty: Bool
        let chars: [Character]
        let compact: [Character]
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

        if let qb = query.bytes, let qc = query.compactBytes {
            var isASCII = true
            var j = 0
            for b in candidate.utf8 {
                if b >= 0x80 { isASCII = false; break }
                if j < qc.count && lowerASCII(b) == qc[j] { j += 1 }
            }
            if isASCII {
                guard (!qc.isEmpty || qb.isEmpty), j == qc.count else { return nil }
                let original = Array(candidate.utf8)
                return score(q: qb, compact: qc, c: original.map(lowerASCII), starts: asciiWordStarts(original))
            }
        }

        let original = Array(candidate)
        let c = original.map { lower($0) }
        guard !query.compact.isEmpty, isSubsequence(query.compact, of: c) else { return nil }
        return score(q: query.chars, compact: query.compact, c: c, starts: wordStarts(original))
    }

    private static func score<T: Equatable>(q: [T], compact: [T], c: [T], starts: [Bool]) -> FuzzyMatch? {
        let lengthRatio = min(1, Double(q.count) / Double(c.count))
        if q == c { return FuzzyMatch(score: 1, matchedIndices: Array(0..<c.count)) }

        if let start = substringIndex(of: q, in: c, wordStarts: starts) {
            let base = start == 0 ? 0.86 : (starts[start] ? 0.72 : 0.55)
            let bonus = (start == 0 || starts[start]) ? 0.12 : 0.1
            return FuzzyMatch(score: base + bonus * lengthRatio, matchedIndices: Array(start..<(start + q.count)))
        }

        guard !compact.isEmpty,
              let indices = subsequence(compact, in: c, wordStarts: starts, preferWordStarts: true)
                         ?? subsequence(compact, in: c, wordStarts: starts, preferWordStarts: false) else { return nil }

        var points = indices.first == 0 ? 3.0 : 0.0
        for (k, idx) in indices.enumerated() {
            if starts[idx] { points += 3 }
            if k > 0 && indices[k - 1] == idx - 1 { points += 2 }
        }
        let maxPoints = Double(indices.count) * 5 + 3
        let density = Double(indices.count) / Double(indices[indices.count - 1] - indices[0] + 1)
        let score = 0.12 + 0.4 * (points / maxPoints) * (0.5 + 0.5 * density)
        return FuzzyMatch(score: min(score, 0.54), matchedIndices: indices)
    }

    public static func bestScore(_ query: String, candidates: [String]) -> Double? {
        bestScore(Query(query), candidates: candidates)
    }

    public static func bestScore(_ query: Query, candidates: [String]) -> Double? {
        candidates.enumerated().compactMap { i, c in
            match(query, in: c).map { i == 0 ? $0.score : $0.score * 0.92 }
        }.max()
    }

    public static func bestScore(_ query: Query, title: String, keywords: [String]) -> Double? {
        bestScore(query, candidates: [title] + keywords)
    }

    static func lower(_ ch: Character) -> Character { ch.lowercased().first ?? ch }
    static func lowerASCII(_ b: UInt8) -> UInt8 { (b >= 0x41 && b <= 0x5A) ? b + 0x20 : b }

    private static func isSubsequence<T: Equatable>(_ q: [T], of c: [T]) -> Bool {
        var j = 0
        for x in c where j < q.count && x == q[j] { j += 1 }
        return j == q.count
    }

    private static func computeWordStarts<T>(_ items: [T], isLower: (T) -> Bool, isUpper: (T) -> Bool, isDigit: (T) -> Bool) -> [Bool] {
        var result = [Bool](repeating: false, count: items.count)
        for i in items.indices {
            if i == 0 { result[i] = true; continue }
            let p = items[i - 1], c = items[i]
            let prevAlnum = isLower(p) || isUpper(p) || isDigit(p)
            let curAlnum = isLower(c) || isUpper(c) || isDigit(c)
            result[i] = (!prevAlnum && curAlnum) || (isLower(p) && isUpper(c)) || ((isLower(p) || isUpper(p)) && isDigit(c))
        }
        return result
    }

    static func asciiWordStarts(_ b: [UInt8]) -> [Bool] {
        computeWordStarts(b, isLower: { $0 >= 0x61 && $0 <= 0x7A }, isUpper: { $0 >= 0x41 && $0 <= 0x5A }, isDigit: { $0 >= 0x30 && $0 <= 0x39 })
    }

    static func wordStarts(_ chars: [Character]) -> [Bool] {
        computeWordStarts(chars, isLower: { $0.isLowercase || ($0.isLetter && !$0.isUppercase) }, isUpper: \.isUppercase, isDigit: \.isNumber)
    }

    private static func substringIndex<T: Equatable>(of q: [T], in c: [T], wordStarts: [Bool]) -> Int? {
        guard !q.isEmpty, q.count <= c.count else { return nil }
        var firstHit: Int?
        for i in 0...(c.count - q.count) where c[i] == q[0] && (1..<q.count).allSatisfy({ c[i + $0] == q[$0] }) {
            if wordStarts[i] { return i }
            firstHit = firstHit ?? i
        }
        return firstHit
    }

    private static func subsequence<T: Equatable>(_ q: [T], in c: [T], wordStarts: [Bool], preferWordStarts: Bool) -> [Int]? {
        var indices: [Int] = []
        indices.reserveCapacity(q.count)
        var pos = 0
        for qc in q {
            guard pos < c.count else { return nil }
            let found: Int? = if let last = indices.last, last + 1 < c.count, c[last + 1] == qc, pos == last + 1 {
                last + 1
            } else if preferWordStarts, let ws = (pos..<c.count).first(where: { c[$0] == qc && wordStarts[$0] }) {
                ws
            } else {
                (pos..<c.count).first(where: { c[$0] == qc })
            }
            guard let idx = found else { return nil }
            indices.append(idx)
            pos = idx + 1
        }
        return indices
    }
}
