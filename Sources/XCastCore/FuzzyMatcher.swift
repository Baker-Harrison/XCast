import Foundation

public struct FuzzyMatch: Equatable {
    public let score: Double, matchedIndices: [Int]
    public init(score: Double, matchedIndices: [Int]) { self.score = score; self.matchedIndices = matchedIndices }
}

public enum FuzzyMatcher {
    public struct Query {
        let chars: [Character], compact: [Character], bytes: [UInt8]?, compactBytes: [UInt8]?
        public init(_ query: String) {
            let t = query.trimmingCharacters(in: .whitespacesAndNewlines)
            chars = Array(t).map(FuzzyMatcher.lower); compact = chars.filter { !$0.isWhitespace }
            let b = t.utf8.allSatisfy({ $0 < 0x80 }) ? t.utf8.map(FuzzyMatcher.lowerASCII) : nil
            bytes = b; compactBytes = b?.filter { $0 != 0x20 && $0 != 0x09 }
        }
    }

    public static func match(_ query: String, in candidate: String) -> FuzzyMatch? { match(Query(query), in: candidate) }
    public static func bestScore(_ query: String, candidates: [String]) -> Double? { bestScore(Query(query), candidates: candidates) }
    public static func bestScore(_ query: Query, title: String, keywords: [String]) -> Double? {
        bestScore(query, title: title, alternatives: keywords)
    }

    public static func bestScore(_ query: Query, candidates: [String]) -> Double? {
        guard let title = candidates.first else { return nil }
        return bestScore(query, title: title, alternatives: candidates.dropFirst())
    }

    private static func bestScore(_ query: Query, title: String, alternatives: some Sequence<String>) -> Double? {
        let keywordWeight = 0.92
        var best = match(query, in: title)?.score
        for candidate in alternatives {
            if let best, best >= keywordWeight { break }
            if let score = match(query, in: candidate)?.score {
                best = max(best ?? 0, score * keywordWeight)
            }
        }
        return best
    }

    public struct WordQuery {
        private let whole: Query
        private let words: [Query]?

        public init(_ input: String) {
            whole = Query(input)
            words = input.contains(" ") ? input.split(separator: " ").map { Query(String($0)) } : nil
        }

        public func score(candidates: [String]) -> Double? {
            guard let words else { return bestScore(whole, candidates: candidates) }
            for word in words {
                guard candidates.contains(where: { match(word, in: $0) != nil }) else { return nil }
            }
            return bestScore(whole, candidates: candidates) ?? 0
        }
    }

    public static func match(_ query: Query, in candidate: String) -> FuzzyMatch? {
        if query.chars.isEmpty { return FuzzyMatch(score: 0, matchedIndices: []) }
        guard !candidate.isEmpty else { return nil }
        if let qb = query.bytes, let qc = query.compactBytes {
            var isASCII = true, j = 0
            for b in candidate.utf8 {
                if b >= 0x80 { isASCII = false; break }
                if j < qc.count && lowerASCII(b) == qc[j] { j += 1 }
            }
            if isASCII {
                guard (!qc.isEmpty || qb.isEmpty), j == qc.count else { return nil }
                let orig = Array(candidate.utf8)
                return score(q: qb, compact: qc, c: orig.map(lowerASCII), starts: asciiWordStarts(orig))
            }
        }
        let orig = Array(candidate), c = orig.map(lower)
        var j = 0; for ch in c where j < query.compact.count && ch == query.compact[j] { j += 1 }
        guard !query.compact.isEmpty, j == query.compact.count else { return nil }
        return score(q: query.chars, compact: query.compact, c: c, starts: wordStarts(orig))
    }

    static func lower(_ ch: Character) -> Character { ch.lowercased().first ?? ch }
    static func lowerASCII(_ b: UInt8) -> UInt8 { (b >= 0x41 && b <= 0x5A) ? b + 0x20 : b }
    static func asciiWordStarts(_ b: [UInt8]) -> [Bool] { wordStarts(b, lo: { $0 >= 0x61 && $0 <= 0x7A }, hi: { $0 >= 0x41 && $0 <= 0x5A }, d: { $0 >= 0x30 && $0 <= 0x39 }) }
    static func wordStarts(_ chars: [Character]) -> [Bool] { wordStarts(chars, lo: { $0.isLowercase || ($0.isLetter && !$0.isUppercase) }, hi: \.isUppercase, d: \.isNumber) }

    private static func wordStarts<T>(_ xs: [T], lo: (T) -> Bool, hi: (T) -> Bool, d: (T) -> Bool) -> [Bool] {
        xs.indices.map { i in
            if i == 0 { return true }
            let p = xs[i - 1], c = xs[i]
            return (!(lo(p) || hi(p) || d(p)) && (lo(c) || hi(c) || d(c))) || (lo(p) && hi(c)) || ((lo(p) || hi(p)) && d(c))
        }
    }

    private static func score<T: Equatable>(q: [T], compact: [T], c: [T], starts: [Bool]) -> FuzzyMatch? {
        if q == c { return FuzzyMatch(score: 1, matchedIndices: Array(0..<c.count)) }
        let ratio = min(1, Double(q.count) / Double(c.count))
        if !q.isEmpty, q.count <= c.count {
            var hit: Int?
            for i in 0...(c.count - q.count) where c[i] == q[0] && (1..<q.count).allSatisfy({ c[i + $0] == q[$0] }) {
                if starts[i] { hit = i; break }; hit = hit ?? i
            }
            if let s = hit {
                return FuzzyMatch(score: (s == 0 ? 0.86 : starts[s] ? 0.72 : 0.55) + ((s == 0 || starts[s]) ? 0.12 : 0.1) * ratio, matchedIndices: Array(s..<(s + q.count)))
            }
        }
        guard !compact.isEmpty, let idx = subseq(compact, in: c, starts: starts, prefer: true) ?? subseq(compact, in: c, starts: starts, prefer: false) else { return nil }
        var pts = idx.first == 0 ? 3.0 : 0.0
        for (k, i) in idx.enumerated() { if starts[i] { pts += 3 }; if k > 0 && idx[k - 1] == i - 1 { pts += 2 } }
        let density = Double(idx.count) / Double(idx[idx.count - 1] - idx[0] + 1)
        return FuzzyMatch(score: min(0.12 + 0.4 * (pts / (Double(idx.count) * 5 + 3)) * (0.5 + 0.5 * density), 0.54), matchedIndices: idx)
    }

    private static func subseq<T: Equatable>(_ q: [T], in c: [T], starts: [Bool], prefer: Bool) -> [Int]? {
        var indices: [Int] = [], pos = 0; indices.reserveCapacity(q.count)
        for qc in q {
            guard pos < c.count else { return nil }
            let found: Int? = if let last = indices.last, last + 1 < c.count, c[last + 1] == qc, pos == last + 1 { last + 1 }
                else if prefer, let ws = (pos..<c.count).first(where: { c[$0] == qc && starts[$0] }) { ws }
                else { (pos..<c.count).first(where: { c[$0] == qc }) }
            guard let idx = found else { return nil }
            indices.append(idx); pos = idx + 1
        }
        return indices
    }
}
