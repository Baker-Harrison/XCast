import Foundation

public struct FrecencyStore: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable { public var count: Int, lastUsed: Date }
    public private(set) var entries: [String: Entry]
    public init(entries: [String: Entry] = [:]) { self.entries = entries }
    public mutating func remove(_ id: String) { entries[id] = nil }

    public mutating func record(_ id: String, at date: Date = Date()) {
        var e = entries[id] ?? Entry(count: 0, lastUsed: date)
        e.count += 1; e.lastUsed = date; entries[id] = e
        if entries.count > 500 { let keep = Set(topIDs(limit: 500)); entries = entries.filter { keep.contains($0.key) } }
    }

    public func score(for id: String, now: Date = Date()) -> Double {
        guard let e = entries[id] else { return 0 }
        return min(1, log2(1 + Double(e.count)) / 5) * (0.35 + 0.65 * pow(0.5, max(0, now.timeIntervalSince(e.lastUsed) / 86_400) / 7))
    }

    public func topIDs(limit: Int, now: Date = Date()) -> [String] {
        entries.keys.compactMap { id -> (String, Double)? in let s = score(for: id, now: now); return s > 0 ? (id, s) : nil }
            .sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }.prefix(limit).map(\.0)
    }
}
