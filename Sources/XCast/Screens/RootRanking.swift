import XCastCore
import XCastKit

@MainActor
enum RootRanking {
    static let resultLimit = 40
    static let minimumScore = 0.2
    static let learnedAliasThreshold = 0.3

    static func rank(_ items: [ResultItem], query: String, usage: UsageRecorder) -> [ResultItem] {
        Signpost.measure("rank") { rankItems(items, query: query, usage: usage) }
    }

    private static func rankItems(_ items: [ResultItem], query: String, usage: UsageRecorder) -> [ResultItem] {
        let prepared = FuzzyMatcher.Query(query)
        let (boosts, learned) = usage.rankingSignals(query: query)
        var scored: [(item: ResultItem, score: Double)] = []
        for item in items {
            let match = FuzzyMatcher.bestScore(prepared, title: item.title, keywords: item.keywords)
            let isLearnedAlias = (learned[item.id] ?? 0) >= learnedAliasThreshold
            guard match != nil || isLearnedAlias else { continue }
            let base = (match ?? 0) + 0.3 * usage.score(for: item.id)
            guard base > minimumScore || isLearnedAlias else { continue }
            scored.append((item: item, score: base + (boosts[item.id] ?? 0)))
        }
        scored.sort { lhs, rhs in
            if lhs.score == rhs.score { return lhs.item.title < rhs.item.title }
            return lhs.score > rhs.score
        }
        return scored.prefix(resultLimit).map(\.item)
    }
}
