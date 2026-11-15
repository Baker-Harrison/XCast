import Foundation

/// Ranks windows for the launcher's main search: typing part of a window title (or the start of an
/// app name) finds the window. Pure, so it's tested without any windows on screen.
enum WindowSearch {
    struct Candidate {
        var title: String
        var appName: String
    }

    /// Indices of matching candidates, best first. Ties keep the input (recently-focused) order.
    static func rank(_ query: String, _ candidates: [Candidate], limit: Int) -> [Int] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { return [] }
        let scored = candidates.enumerated().compactMap { i, c -> (Int, Int)? in
            let s = score(q, c)
            return s > 0 ? (i, s) : nil
        }
        return scored.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }.prefix(limit).map(\.0)
    }

    static func score(_ q: String, _ c: Candidate) -> Int {
        let opts: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if let r = c.title.range(of: q, options: opts) {
            if r.lowerBound == c.title.startIndex { return 300 }
            return isWordStart(c.title, r.lowerBound) ? 220 : 150
        }
        if let r = c.appName.range(of: q, options: opts), r.lowerBound == c.appName.startIndex || isWordStart(c.appName, r.lowerBound) {
            return 100
        }
        // Several words: each one somewhere in the title or app name ("safari docs").
        let words = q.split(whereSeparator: \.isWhitespace)
        if words.count > 1 {
            let haystack = c.title + " " + c.appName
            if words.allSatisfy({ haystack.range(of: $0, options: opts) != nil }) { return 80 }
        }
        return 0
    }

    private static func isWordStart(_ s: String, _ i: String.Index) -> Bool {
        guard i > s.startIndex else { return true }
        let prev = s[s.index(before: i)]
        return !prev.isLetter && !prev.isNumber
    }
}
