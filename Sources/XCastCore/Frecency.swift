import Foundation

/// Tracks how often and how recently items were used, so the launcher can
/// rank frequently used apps and commands higher ("frecency").
public struct FrecencyStore: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var count: Int
        public var lastUsed: Date
    }

    public private(set) var entries: [String: Entry]

    public init(entries: [String: Entry] = [:]) {
        self.entries = entries
    }

    public mutating func record(_ id: String, at date: Date = Date()) {
        var entry = entries[id] ?? Entry(count: 0, lastUsed: date)
        entry.count += 1
        entry.lastUsed = date
        entries[id] = entry
        prune()
    }

    public mutating func remove(_ id: String) {
        entries[id] = nil
    }

    /// A score in `0...1`. Usage count grows logarithmically, and decays
    /// with a half-life of about a week since last use.
    public func score(for id: String, now: Date = Date()) -> Double {
        guard let entry = entries[id] else { return 0 }
        let days = max(0, now.timeIntervalSince(entry.lastUsed) / 86_400)
        let recency = pow(0.5, days / 7)
        let frequency = min(1, log2(1 + Double(entry.count)) / 5)
        return frequency * (0.35 + 0.65 * recency)
    }

    /// IDs ordered by score, best first.
    public func topIDs(limit: Int, now: Date = Date()) -> [String] {
        var scored: [(id: String, score: Double)] = []
        for id in entries.keys {
            let value = score(for: id, now: now)
            if value > 0 { scored.append((id: id, score: value)) }
        }
        scored.sort { lhs, rhs in
            if lhs.score == rhs.score { return lhs.id < rhs.id }
            return lhs.score > rhs.score
        }
        return scored.prefix(limit).map { $0.id }
    }

    private mutating func prune(maxEntries: Int = 500) {
        guard entries.count > maxEntries else { return }
        let keep = Set(topIDs(limit: maxEntries))
        entries = entries.filter { keep.contains($0.key) }
    }
}
