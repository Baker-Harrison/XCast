import Foundation

public struct ToolEntry: Sendable, Equatable {
    public var id: String
    public var name: String
    public var input: JSONValue
    public var result: String?
    public var isError: Bool
    public var subagentSteps: Int

    public var summary: ToolSummary { ToolSummary.describe(name: name, input: input) }
    public var isFinished: Bool { result != nil }
}

public enum PermissionResolution: String, Codable, Sendable, Equatable {
    case allowed, allowedAlways, denied, answered, expired

    public var title: String {
        switch self {
        case .allowed: "Allowed"
        case .allowedAlways: "Always allowed"
        case .denied: "Denied"
        case .answered: "Answered"
        case .expired: "No longer waiting"
        }
    }
}

public struct TranscriptEntry: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        case user(String, attachments: [AgentAttachment])
        case assistant(text: String, messageID: String?, isStreaming: Bool)
        case tool(ToolEntry)
        case permission(PermissionRequest, PermissionResolution?)
        case notice(String, isError: Bool)
        case finished(TurnOutcome)
    }

    public var id: String
    public var kind: Kind
    public var date: Date
}

public struct Transcript: Sendable, Equatable {
    public private(set) var entries: [TranscriptEntry] = []
    public private(set) var isThinking = false
    public private(set) var touchedFiles: [String] = []
    public private(set) var totalCostUSD: Double = 0
    public private(set) var sessionID: String?
    public private(set) var activeModel: String?
    private var nextIndex = 0

    public init() {}

    public var pendingPermissions: [PermissionRequest] {
        entries.compactMap { entry in
            if case .permission(let request, nil) = entry.kind { return request }
            return nil
        }
    }

    public var userMessages: [String] {
        entries.compactMap { entry in
            if case .user(let text, _) = entry.kind { return text }
            return nil
        }
    }

    public var assistantTexts: [String] {
        entries.compactMap { entry in
            if case .assistant(let text, _, _) = entry.kind { return text }
            return nil
        }
    }

    public var toolDetails: [String] {
        entries.compactMap { entry in
            if case .tool(let tool) = entry.kind { return tool.summary.detail }
            return nil
        }
    }

    public var lastAssistantText: String? { assistantTexts.last { !$0.isEmpty } }

    public var lastOutcome: TurnOutcome? {
        for entry in entries.reversed() {
            if case .finished(let outcome) = entry.kind { return outcome }
            if case .user = entry.kind { return nil }
        }
        return nil
    }

    public var activityLine: String? {
        if !pendingPermissions.isEmpty { return "Waiting for you" }
        for entry in entries.reversed() {
            switch entry.kind {
            case .tool(let tool) where !tool.isFinished:
                return [tool.summary.title, tool.summary.detail].compactMap { $0 }.joined(separator: " ")
            case .assistant(_, _, true): return "Writing…"
            case .user: return isThinking ? "Thinking…" : nil
            default: continue
            }
        }
        return nil
    }

    public mutating func appendUser(_ text: String, attachments: [AgentAttachment] = [], at date: Date) {
        append(.user(text, attachments: attachments), at: date)
    }

    public mutating func appendNotice(_ text: String, isError: Bool, at date: Date) {
        append(.notice(text, isError: isError), at: date)
    }

    public mutating func resolve(_ requestID: String, as resolution: PermissionResolution) {
        guard let index = entries.lastIndex(where: { entry in
            if case .permission(let request, nil) = entry.kind { return request.requestID == requestID }
            return false
        }), case .permission(let request, _) = entries[index].kind else { return }
        entries[index].kind = .permission(request, resolution)
    }

    public mutating func expirePendingPermissions() {
        for request in pendingPermissions { resolve(request.requestID, as: .expired) }
        finishStreaming()
    }

    public mutating func apply(_ event: AgentEvent, at date: Date) {
        switch event {
        case .started(let sessionID, let model):
            self.sessionID = sessionID
            activeModel = model
        case .assistantDelta(let messageID, let text):
            isThinking = false
            if let last = entries.indices.last, case .assistant(let existing, let id, true) = entries[last].kind, id == messageID {
                entries[last].kind = .assistant(text: existing + text, messageID: id, isStreaming: true)
            } else {
                append(.assistant(text: text, messageID: messageID, isStreaming: true), at: date)
            }
        case .thinkingDelta:
            isThinking = true
        case .assistantText(let messageID, let text):
            isThinking = false
            if let index = entries.lastIndex(where: { entry in
                if case .assistant(_, let id, true) = entry.kind { return id == messageID }
                return false
            }) {
                entries[index].kind = .assistant(text: text, messageID: messageID, isStreaming: false)
            } else if !text.isEmpty {
                append(.assistant(text: text, messageID: messageID, isStreaming: false), at: date)
            }
        case .toolCall(let id, let name, let input):
            isThinking = false
            finishStreaming()
            guard !entries.contains(where: { $0.id == "tool:\(id)" }) else { return }
            entries.append(TranscriptEntry(id: "tool:\(id)", kind: .tool(ToolEntry(id: id, name: name, input: input, result: nil,
                                                                                   isError: false, subagentSteps: 0)), date: date))
            if let path = ToolSummary.touchedPath(name: name, input: input), !touchedFiles.contains(path) { touchedFiles.append(path) }
        case .toolResult(let id, let text, let isError):
            updateTool(id) { $0.result = text; $0.isError = isError }
        case .subagentActivity(let parentID):
            updateTool(parentID) { $0.subagentSteps += 1 }
        case .permission(let request):
            append(.permission(request, nil), at: date)
        case .turnFinished(let outcome):
            isThinking = false
            finishStreaming()
            totalCostUSD += outcome.costUSD
            append(.finished(outcome), at: date)
        case .notice(let text):
            append(.notice(text, isError: false), at: date)
        case .controlResponse, .rateLimit, .ignored:
            break
        }
    }

    private mutating func updateTool(_ id: String, _ change: (inout ToolEntry) -> Void) {
        guard let index = entries.lastIndex(where: { $0.id == "tool:\(id)" }),
              case .tool(var tool) = entries[index].kind else { return }
        change(&tool)
        entries[index].kind = .tool(tool)
    }

    private mutating func finishStreaming() {
        for index in entries.indices {
            if case .assistant(let text, let id, true) = entries[index].kind {
                entries[index].kind = .assistant(text: text, messageID: id, isStreaming: false)
            }
        }
    }

    private mutating func append(_ kind: TranscriptEntry.Kind, at date: Date) {
        nextIndex += 1
        entries.append(TranscriptEntry(id: "entry:\(nextIndex)", kind: kind, date: date))
    }
}
