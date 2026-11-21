import Foundation
import XCastCore

public struct SearchDocument: Codable, Sendable, Equatable {
    public var threadID: String
    public var prompts: String
    public var tools: String
    public var replies: String

    public static let replyBudget = 20_000

    public init(threadID: String, prompts: String = "", tools: String = "", replies: String = "") {
        self.threadID = threadID
        self.prompts = prompts
        self.tools = tools
        self.replies = replies
    }

    public init(threadID: String, transcript: Transcript) {
        self.threadID = threadID
        prompts = transcript.userMessages.joined(separator: "\n")
        tools = (transcript.toolDetails + transcript.touchedFiles).joined(separator: "\n")
        replies = String(transcript.assistantTexts.joined(separator: "\n").suffix(Self.replyBudget))
    }

    public var semanticText: String {
        String((prompts + "\n" + replies.prefix(600)).prefix(1200))
    }
}

public struct SearchQuery: Sendable, Equatable {
    public var terms: [String]
    public var text: String
    public var statuses: Set<Attention>
    public var since: Date?
    public var folder: String?

    public static func parse(_ raw: String, now: Date, calendar: Calendar = .current) -> SearchQuery {
        var words = raw.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        var statuses = Set<Attention>()
        var since: Date?
        var folder: String?
        let startOfToday = calendar.startOfDay(for: now)
        var index = 0
        while index < words.count {
            let word = words[index]
            let next = index + 1 < words.count ? words[index + 1] : nil
            if word.hasPrefix("is:"), let status = Self.status(String(word.dropFirst(3))) {
                statuses.insert(status)
                words.remove(at: index)
            } else if word == "today" {
                since = startOfToday
                words.remove(at: index)
            } else if word == "yesterday" {
                since = calendar.date(byAdding: .day, value: -1, to: startOfToday)
                words.remove(at: index)
            } else if (word == "last" || word == "this"), next == "week" || next == "month" {
                since = calendar.date(byAdding: next == "week" ? .day : .month, value: next == "week" ? -7 : -1, to: startOfToday)
                words.removeSubrange(index...(index + 1))
            } else if word == "in", let next, words.count > 2 || index == 0 {
                folder = next
                words.removeSubrange(index...(index + 1))
            } else {
                index += 1
            }
        }
        let text = words.joined(separator: " ")
        return SearchQuery(terms: SearchTokenizer.tokens(text), text: text, statuses: statuses, since: since, folder: folder)
    }

    private static func status(_ word: String) -> Attention? {
        switch word {
        case "running", "working", "active": .working
        case "waiting", "blocked", "needs", "needsyou": .needsYou
        case "review", "unread": .review
        case "done", "finished", "complete": .done
        case "recent": .recent
        case "archived": .archived
        default: nil
        }
    }

    public var isEmpty: Bool { terms.isEmpty && statuses.isEmpty && since == nil && folder == nil }
}

public enum SearchTokenizer {
    public static func tokens(_ text: String) -> [String] {
        text.lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .filter { $0.count > 1 || $0.first?.isNumber == true }
            .map { stem(String($0)) }
    }

    public static func stem(_ word: String) -> String {
        guard word.count > 4 else { return word }
        for suffix in ["ing", "ed", "es", "s"] where word.hasSuffix(suffix) && !word.hasSuffix("ss") {
            return String(word.dropLast(suffix.count))
        }
        return word
    }
}

public struct ThreadSearchIndex: Sendable {
    struct Field {
        let weight: Double
        let tokens: Set<String>
    }

    private var fields: [String: [Field]] = [:]
    private var documentFrequency: [String: Int] = [:]
    private var count = 0

    public init(threads: [AgentThread], documents: [String: SearchDocument]) {
        for thread in threads {
            let document = documents[thread.id] ?? SearchDocument(threadID: thread.id)
            let threadFields = [
                Field(weight: 3, tokens: Set(SearchTokenizer.tokens(thread.title))),
                Field(weight: 2, tokens: Set(SearchTokenizer.tokens(thread.folderName))),
                Field(weight: 2, tokens: Set(SearchTokenizer.tokens(document.prompts))),
                Field(weight: 1.2, tokens: Set(SearchTokenizer.tokens(document.tools))),
                Field(weight: 0.8, tokens: Set(SearchTokenizer.tokens(document.replies))),
            ]
            fields[thread.id] = threadFields
            for token in threadFields.reduce(into: Set<String>(), { $0.formUnion($1.tokens) }) {
                documentFrequency[token, default: 0] += 1
            }
            count += 1
        }
    }

    public func textScore(threadID: String, terms: [String]) -> Double {
        guard let threadFields = fields[threadID], !terms.isEmpty else { return 0 }
        var total = 0.0
        var matched = 0
        for (position, term) in terms.enumerated() {
            let allowsPrefix = position == terms.count - 1 && term.count >= 2
            var best = 0.0
            for field in threadFields {
                if field.tokens.contains(term) {
                    best = max(best, field.weight)
                } else if allowsPrefix || term.count >= 4, field.tokens.contains(where: { $0.hasPrefix(term) }) {
                    best = max(best, field.weight * 0.7)
                }
            }
            guard best > 0 else { continue }
            matched += 1
            let frequency = Double(documentFrequency[term] ?? 1)
            total += best * (1 + log(Double(max(count, 1)) / frequency))
        }
        let coverage = Double(matched) / Double(terms.count)
        return coverage < 0.5 ? 0 : total * coverage * coverage / Double(terms.count)
    }
}

public enum ThreadSearch {
    public static func rank(_ threads: [AgentThread], query raw: String, index: ThreadSearchIndex, now: Date,
                            similarity: (String) -> Double? = { _ in nil }) -> [AgentThread] {
        var query = SearchQuery.parse(raw, now: now)
        if let folder = query.folder, !threads.contains(where: { $0.folderName.lowercased().contains(folder) }) {
            query.terms += SearchTokenizer.tokens(folder)
            query.text += " " + folder
            query.folder = nil
        }
        let fuzzy = FuzzyMatcher.Query(query.text)
        let candidates = threads.filter { thread in
            let attention = AttentionRanking.attention(of: thread, now: now)
            if !query.statuses.isEmpty, !query.statuses.contains(attention) { return false }
            if query.statuses.isEmpty, attention == .archived, !query.terms.isEmpty, raw.count < 3 { return false }
            if let since = query.since, thread.updatedAt < since { return false }
            if let folder = query.folder, !thread.folderName.lowercased().contains(folder) { return false }
            return true
        }
        guard !query.terms.isEmpty else {
            return AttentionRanking.ordered(candidates, now: now).flatMap(\.1)
        }
        let scored = candidates.compactMap { thread -> (AgentThread, Double)? in
            let text = index.textScore(threadID: thread.id, terms: query.terms)
            let title = FuzzyMatcher.bestScore(fuzzy, candidates: [thread.title, thread.folderName]) ?? 0
            let meaning = max(0, (similarity(thread.id) ?? 0) - 0.35) * 4
            let relevance = text + 2 * title + meaning
            guard relevance > 0.25 else { return nil }
            let attention = AttentionRanking.attention(of: thread, now: now)
            let urgency = attention <= .working ? 0.3 : (attention == .archived ? -0.5 : 0)
            return (thread, relevance + urgency + 0.2 * AttentionRanking.score(of: thread, now: now))
        }
        return scored.sorted { $0.1 == $1.1 ? $0.0.updatedAt > $1.0.updatedAt : $0.1 > $1.1 }.map(\.0)
    }
}
