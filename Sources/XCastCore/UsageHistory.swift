import Foundation

public struct UsageContext: Sendable {
    public var now: Date, frontApp: String?, calendar: Calendar
    public init(now: Date = Date(), frontApp: String? = nil, calendar: Calendar = .current) { self.now = now; self.frontApp = frontApp; self.calendar = calendar }
}

public struct UsageHistory: Codable, Equatable, Sendable {
    public struct Event: Codable, Equatable, Sendable { public var id: String, date: Date, query: String, frontApp: String?, previousID: String? }
    public static let maxEvents = 2_000, queryRetention: TimeInterval = 90 * 86_400, sequenceWindow: TimeInterval = 30 * 60
    public private(set) var events: [Event]

    public init(events: [Event] = []) { self.events = events }
    public static func normalized(_ query: String) -> String { query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    public mutating func remove(_ id: String) { events.removeAll { $0.id == id } }
    public mutating func clear() { events = [] }
    public func boosts(query: String, context: UsageContext) -> [String: Double] { rankingSignals(query: query, context: context).boosts }
    public func learnedStrength(query: String, context: UsageContext) -> [String: Double] { rankingSignals(query: query, context: context).learned }

    public mutating func record(_ id: String, query: String, context: UsageContext) {
        events.append(Event(id: id, date: context.now, query: Self.normalized(query), frontApp: context.frontApp, previousID: events.last?.id))
        if events.count > Self.maxEvents { events.removeFirst(events.count - Self.maxEvents) }
        expireQueries(now: context.now)
    }

    @discardableResult
    public mutating func expireQueries(now: Date) -> Bool {
        var changed = false
        for i in events.indices where !events[i].query.isEmpty && now.timeIntervalSince(events[i].date) > Self.queryRetention {
            events[i].query = ""
            changed = true
        }
        return changed
    }

    public func rankingSignals(query: String, context: UsageContext) -> (boosts: [String: Double], learned: [String: Double]) {
        let q = Self.normalized(query)
        var boosts: [String: Double] = [:], learned: [String: Double] = [:]
        for (id, s) in signals(query: q, context: context) {
            let b = 0.45 * s.learned + 0.12 * s.time + 0.12 * s.app + 0.16 * s.sequence
            if b > 0 { boosts[id] = b }
            if !q.isEmpty, s.learned > 0 { learned[id] = s.learned }
        }
        return (boosts, learned)
    }

    public func predictions(context: UsageContext, frecency: FrecencyStore, limit: Int) -> [String] {
        var scored = signals(query: "", context: context).reduce(into: [String: Double]()) { out, p in
            out[p.key] = 0.3 * frecency.score(for: p.key, now: context.now) + 0.3 * p.value.time + 0.2 * p.value.app + 0.2 * p.value.sequence
        }
        for id in frecency.topIDs(limit: limit, now: context.now) where scored[id] == nil { scored[id] = 0.3 * frecency.score(for: id, now: context.now) }
        return scored.filter { $0.value > 0 }.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(limit).map(\.key)
    }

    private struct Signals { var total = 0.0, count = 0, learned = 0.0, time = 0.0, app = 0.0, sequence = 0.0 }

    private func signals(query: String, context: UsageContext) -> [String: Signals] {
        let anchor = events.last.flatMap { context.now.timeIntervalSince($0.date) <= Self.sequenceWindow ? $0.id : nil }
        let nowHour = context.calendar.component(.hour, from: context.now), nowWeekend = context.calendar.isDateInWeekend(context.now)
        var buckets: [Int: (hour: Int, weekend: Bool)] = [:], acc: [String: Signals] = [:]
        for e in events {
            let decay = pow(0.5, max(0, context.now.timeIntervalSince(e.date) / 86_400) / 30)
            let b = Int((e.date.timeIntervalSinceReferenceDate / 1_800).rounded(.down))
            let kind = buckets[b] ?? {
                let start = Date(timeIntervalSinceReferenceDate: Double(b) * 1_800)
                let v = (context.calendar.component(.hour, from: start), context.calendar.isDateInWeekend(start))
                buckets[b] = v; return v
            }()
            var s = acc[e.id] ?? Signals()
            s.total += decay; s.count += 1
            if !query.isEmpty, !e.query.isEmpty { s.learned += decay * (query == e.query ? 1.0 : e.query.hasPrefix(query) ? 0.6 : query.hasPrefix(e.query) ? 0.5 : 0.0) }
            let gap = abs(kind.hour - nowHour), hd = min(gap, 24 - gap)
            s.time += decay * (hd == 0 ? 1.0 : hd == 1 ? 0.5 : hd == 2 ? 0.15 : 0.0) * (kind.weekend == nowWeekend ? 1 : 0.5)
            if let frontApp = context.frontApp, e.frontApp == frontApp { s.app += decay }
            if let anchor, e.previousID == anchor { s.sequence += decay }
            acc[e.id] = s
        }
        return acc.mapValues { s in
            let conf = min(1, Double(s.count) / 4), share = s.total > 0 ? 1 / s.total : 0
            return Signals(learned: min(1, s.learned / 2.5), time: min(1, s.time * share) * conf, app: min(1, s.app * share) * conf, sequence: min(1, s.sequence / 2))
        }
    }
}
