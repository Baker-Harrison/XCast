import Foundation

public enum AgentRunState: String, Codable, Sendable, Equatable {
    case idle
    case running
    case waitingForYou
    case failed
    case interrupted
}

public struct AgentThread: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var sessionID: String
    public var folder: String
    public var title: String
    public var titleIsGenerated: Bool
    public var options: LaunchOptions
    public var state: AgentRunState
    public var createdAt: Date
    public var updatedAt: Date
    public var lastViewedAt: Date?
    public var finishedAt: Date?
    public var doneAt: Date?
    public var archivedAt: Date?
    public var isPinned: Bool
    public var lastMessage: String
    public var costUSD: Double
    public var touchedFiles: [String]
    public var hasLaunched: Bool

    public init(id: String = UUID().uuidString, sessionID: String = UUID().uuidString.lowercased(), folder: String,
                title: String, options: LaunchOptions, createdAt: Date) {
        self.id = id
        self.sessionID = sessionID
        self.folder = folder
        self.title = title
        self.titleIsGenerated = false
        self.options = options
        self.state = .idle
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.lastViewedAt = createdAt
        self.isPinned = false
        self.lastMessage = ""
        self.costUSD = 0
        self.touchedFiles = []
        self.hasLaunched = false
    }

    public var folderName: String { URL(fileURLWithPath: folder).lastPathComponent }

    public var hasUnseenResult: Bool {
        guard let finishedAt else { return false }
        return finishedAt > (lastViewedAt ?? .distantPast)
    }

    public var isDone: Bool { doneAt != nil }
    public var isArchived: Bool { archivedAt != nil }
}

public enum AgentTitle {
    public static let maximumLength = 60

    public static func from(prompt: String) -> String {
        let firstLine = prompt.split(whereSeparator: \.isNewline).first.map(String.init) ?? prompt
        let collapsed = firstLine.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !collapsed.isEmpty else { return "New thread" }
        guard collapsed.count > maximumLength else { return collapsed }
        let cut = collapsed.prefix(maximumLength)
        let atWord = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return atWord.trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:-")) + "…"
    }

    public static func cleaned(generated: String) -> String? {
        let line = generated.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let trimmed = line.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'`*#.").union(.whitespaces))
        guard !trimmed.isEmpty, trimmed.count <= 80 else { return nil }
        return trimmed
    }
}

public enum AgentLogRecord: Codable, Sendable, Equatable {
    case cli(String)
    case user(String, Date)
    case message(String, attachments: [AgentAttachment], Date)
    case resolution(requestID: String, PermissionResolution)
    case notice(String, isError: Bool, Date)

    public static func persistable(_ line: String) -> Bool {
        !line.hasPrefix("{\"type\":\"stream_event\"") && !line.contains("\"subtype\":\"thinking_tokens\"")
    }
}
