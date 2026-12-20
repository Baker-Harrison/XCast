import XCastCore
import XCastKit

@MainActor
enum RootRanking {
    static let resultLimit = 40
    static let minimumScore = 0.2
    static let learnedAliasThreshold = 0.3

    static func rank(_ items: [ResultItem], query: String, usage: UsageRecorder, focused: Bool = false) -> [ResultItem] {
        Signpost.measure("rank") { rankItems(items, query: query, usage: usage, focused: focused) }
    }

    private static func matchesLauncher(_ item: ResultItem, query: String) -> Bool {
        if item.id.hasPrefix("app:") || item.id.hasPrefix("tool:") || item.id.hasPrefix("quicklink:") { return true }
        if item.title.caseInsensitiveCompare(query) == .orderedSame { return true }
        if item.id.hasPrefix("module:") {
            if item.accessory?.contains(where: { "⌘⌥⌃⇧".contains($0) }) == true { return false }
            if item.id.hasSuffix(":settings") || item.id.hasSuffix(":show") {
                return item.title.lowercased().hasPrefix(query.lowercased())
            }
            return query.count >= 2 && item.title.localizedCaseInsensitiveContains(query)
        }
        return item.title.localizedCaseInsensitiveContains(query)
            || item.keywords.contains { $0.caseInsensitiveCompare(query) == .orderedSame }
    }

    private static func rankItems(_ items: [ResultItem], query: String, usage: UsageRecorder, focused: Bool) -> [ResultItem] {
        let prepared = FuzzyMatcher.Query(query)
        let (boosts, learned) = usage.rankingSignals(query: query)
        var scored: [(item: ResultItem, score: Double)] = []
        for item in items {
            let match = FuzzyMatcher.bestScore(prepared, title: item.title, keywords: item.keywords)
            let isLearnedAlias = (learned[item.id] ?? 0) >= learnedAliasThreshold
            guard match != nil || isLearnedAlias else { continue }
            if focused && !isLearnedAlias && !matchesLauncher(item, query: query) { continue }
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
