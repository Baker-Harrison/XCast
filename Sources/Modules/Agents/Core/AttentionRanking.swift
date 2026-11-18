import Foundation

public enum Attention: Int, Sendable, CaseIterable, Comparable {
    case needsYou
    case review
    case working
    case recent
    case done
    case archived

    public static func < (lhs: Attention, rhs: Attention) -> Bool { lhs.rawValue < rhs.rawValue }

    public var title: String {
        switch self {
        case .needsYou: "Needs You"
        case .review: "Ready to Review"
        case .working: "Working"
        case .recent: "Recent"
        case .done: "Done"
        case .archived: "Archived"
        }
    }

    public var symbol: String {
        switch self {
        case .needsYou: "exclamationmark.bubble.fill"
        case .review: "eye.fill"
        case .working: "circle.dotted"
        case .recent: "clock"
        case .done: "checkmark.circle.fill"
        case .archived: "archivebox"
        }
    }
}

public enum AttentionRanking {
    public static let staleAfter: TimeInterval = 3 * 86_400

    public static func attention(of thread: AgentThread, now: Date) -> Attention {
        if thread.isArchived { return .archived }
        if thread.isDone { return .done }
        switch thread.state {
        case .waitingForYou, .failed: return .needsYou
        case .running: return .working
        case .idle, .interrupted:
            if thread.hasUnseenResult { return .review }
            if now.timeIntervalSince(thread.updatedAt) > staleAfter, !thread.isPinned { return .done }
            return .recent
        }
    }

    public static func score(of thread: AgentThread, now: Date, folderUsage: Double = 0) -> Double {
        let hours = max(0, now.timeIntervalSince(thread.updatedAt) / 3600)
        let recency = pow(0.5, hours / 24)
        return recency + (thread.isPinned ? 1 : 0) + 0.3 * folderUsage + (thread.hasUnseenResult ? 0.5 : 0)
    }

    public static func ordered(_ threads: [AgentThread], now: Date,
                               folderUsage: (String) -> Double = { _ in 0 }) -> [(Attention, [AgentThread])] {
        let grouped = Dictionary(grouping: threads) { attention(of: $0, now: now) }
        return Attention.allCases.compactMap { group in
            guard let members = grouped[group], !members.isEmpty else { return nil }
            let sorted = members.sorted { lhs, rhs in
                let left = score(of: lhs, now: now, folderUsage: folderUsage(lhs.folder))
                let right = score(of: rhs, now: now, folderUsage: folderUsage(rhs.folder))
                return left == right ? lhs.updatedAt > rhs.updatedAt : left > right
            }
            return (group, sorted)
        }
    }
}
