import Foundation

public struct UsageHistory: Codable, Equatable, Sendable {
    public struct Event: Codable, Equatable, Sendable {
        public var id: String
        public var date: Date
        public var query: String
        public var frontApp: String?
        public var previousID: String?
    }

    public static let maxEvents = 2_000
    public static let queryRetention: TimeInterval = 90 * 86_400
    public static let sequenceWindow: TimeInterval = 30 * 60

    public private(set) var events: [Event]

    public init(events: [Event] = []) {
        self.events = events
    }

    public static func normalized(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public mutating func record(_ id: String, query: String, context: UsageContext) {
        events.append(Event(id: id, date: context.now, query: UsageHistory.normalized(query),
                            frontApp: context.frontApp, previousID: events.last?.id))
        prune(now: context.now)
    }

    public mutating func remove(_ id: String) {
        events.removeAll { $0.id == id }
    }

    public mutating func clear() {
        events = []
    }

    public func boosts(query: String, context: UsageContext) -> [String: Double] {
        rankingSignals(query: query, context: context).boosts
    }

    public func rankingSignals(query: String, context: UsageContext) -> (boosts: [String: Double], learned: [String: Double]) {
        let normalized = UsageHistory.normalized(query)
        var boosts: [String: Double] = [:]
        var learned: [String: Double] = [:]
        for (id, s) in signals(query: normalized, context: context) {
            let boost = 0.45 * s.learned + 0.12 * s.time + 0.12 * s.app + 0.16 * s.sequence
            if boost > 0 { boosts[id] = boost }
            if !normalized.isEmpty, s.learned > 0 { learned[id] = s.learned }
        }
        return (boosts, learned)
    }

    public func learnedStrength(query: String, context: UsageContext) -> [String: Double] {
        let normalized = UsageHistory.normalized(query)
        guard !normalized.isEmpty else { return [:] }
        return signals(query: normalized, context: context).compactMapValues { $0.learned > 0 ? $0.learned : nil }
    }

    public func predictions(context: UsageContext, frecency: FrecencyStore, limit: Int) -> [String] {
        var scored = signals(query: "", context: context).reduce(into: [String: Double]()) { out, pair in
            out[pair.key] = 0.3 * frecency.score(for: pair.key, now: context.now) + 0.3 * pair.value.time + 0.2 * pair.value.app + 0.2 * pair.value.sequence
        }
        for id in frecency.topIDs(limit: limit, now: context.now) where scored[id] == nil {
            scored[id] = 0.3 * frecency.score(for: id, now: context.now)
        }
        return scored.filter { $0.value > 0 }
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .prefix(limit)
            .map(\.key)
    }

    struct Signals {
        var total = 0.0
        var count = 0
        var learned = 0.0
        var time = 0.0
        var app = 0.0
        var sequence = 0.0
    }

    private func signals(query: String, context: UsageContext) -> [String: Signals] {
        let sequenceAnchor = events.last.flatMap { context.now.timeIntervalSince($0.date) <= UsageHistory.sequenceWindow ? $0.id : nil }
        let nowHour = context.calendar.component(.hour, from: context.now)
        let nowIsWeekend = context.calendar.isDateInWeekend(context.now)
        var bucketKinds: [Int: (hour: Int, weekend: Bool)] = [:]
        func kind(of date: Date) -> (hour: Int, weekend: Bool) {
            let bucket = Int((date.timeIntervalSinceReferenceDate / 1_800).rounded(.down))
            if let cached = bucketKinds[bucket] { return cached }
            let start = Date(timeIntervalSinceReferenceDate: Double(bucket) * 1_800)
            let value = (context.calendar.component(.hour, from: start), context.calendar.isDateInWeekend(start))
            bucketKinds[bucket] = value
            return value
        }

        var acc: [String: Signals] = [:]
        for event in events {
            let decay = pow(0.5, max(0, context.now.timeIntervalSince(event.date) / 86_400) / 30)
            var s = acc[event.id] ?? Signals()
            s.total += decay
            s.count += 1
            s.learned += decay * UsageHistory.queryAffinity(typed: query, recorded: event.query)
            let eventKind = kind(of: event.date)
            s.time += decay * UsageHistory.hourAffinity(eventKind.hour, nowHour) * (eventKind.weekend == nowIsWeekend ? 1 : 0.5)
            if let frontApp = context.frontApp, event.frontApp == frontApp { s.app += decay }
            if let sequenceAnchor, event.previousID == sequenceAnchor { s.sequence += decay }
            acc[event.id] = s
        }

        return acc.mapValues { s in
            let confidence = min(1, Double(s.count) / 4)
            let share = s.total > 0 ? 1 / s.total : 0
            return Signals(learned: min(1, s.learned / 2.5),
                           time: min(1, s.time * share) * confidence,
                           app: min(1, s.app * share) * confidence,
                           sequence: min(1, s.sequence / 2))
        }
    }

    static func queryAffinity(typed: String, recorded: String) -> Double {
        guard !typed.isEmpty, !recorded.isEmpty else { return 0 }
        if typed == recorded { return 1 }
        if recorded.hasPrefix(typed) { return 0.6 }
        if typed.hasPrefix(recorded) { return 0.5 }
        return 0
    }

    static func hourAffinity(_ lhs: Int, _ rhs: Int) -> Double {
        let gap = abs(lhs - rhs)
        switch min(gap, 24 - gap) {
        case 0: return 1
        case 1: return 0.5
        case 2: return 0.15
        default: return 0
        }
    }

    private mutating func prune(now: Date) {
        if events.count > UsageHistory.maxEvents {
            events.removeFirst(events.count - UsageHistory.maxEvents)
        }
        for index in events.indices where now.timeIntervalSince(events[index].date) > UsageHistory.queryRetention {
            events[index].query = ""
        }
    }
}
