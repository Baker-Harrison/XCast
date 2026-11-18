import Foundation

public struct PermissionRequest: Codable, Sendable, Equatable {
    public var requestID: String
    public var toolName: String
    public var displayName: String
    public var input: JSONValue
    public var summary: String
    public var suggestions: JSONValue?
    public var toolUseID: String?

    public var isQuestion: Bool { toolName == "AskUserQuestion" }
}

public struct RateLimitSnapshot: Codable, Sendable, Equatable {
    public var fiveHour: Double?
    public var sevenDay: Double?
    public var resetsAt: Date?
}

public struct TurnOutcome: Codable, Sendable, Equatable {
    public var isError: Bool
    public var text: String
    public var costUSD: Double
    public var durationSeconds: Double
}

public enum AgentEvent: Sendable, Equatable {
    case started(sessionID: String, model: String)
    case assistantDelta(messageID: String?, text: String)
    case thinkingDelta(text: String)
    case assistantText(messageID: String?, text: String)
    case toolCall(id: String, name: String, input: JSONValue)
    case toolResult(id: String, text: String, isError: Bool)
    case subagentActivity(parentToolID: String)
    case permission(PermissionRequest)
    case controlResponse(requestID: String, succeeded: Bool, payload: JSONValue)
    case turnFinished(TurnOutcome)
    case rateLimit(RateLimitSnapshot)
    case notice(String)
    case ignored

    public static func decode(_ line: String) -> [AgentEvent] {
        guard let json = JSONValue.parse(line) else {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? [] : [.notice(trimmed)]
        }
        return decode(json)
    }

    public static func decode(_ json: JSONValue) -> [AgentEvent] {
        let parent = json["parent_tool_use_id"]?.string
        switch json["type"]?.string {
        case "system": return [system(json)]
        case "stream_event": return parent == nil ? streamEvent(json) : []
        case "assistant": return parent.map { [.subagentActivity(parentToolID: $0)] } ?? assistant(json)
        case "user": return parent == nil ? toolResults(json) : []
        case "control_request": return [controlRequest(json)]
        case "control_response": return [controlResponse(json)]
        case "result": return [result(json)]
        case "rate_limit_event": return [rateLimit(json)]
        default: return [.ignored]
        }
    }

    private static func system(_ json: JSONValue) -> AgentEvent {
        switch json["subtype"]?.string {
        case "init":
            return .started(sessionID: json["session_id"]?.string ?? "", model: json["model"]?.string ?? "")
        case "compact_boundary":
            return .notice("Conversation compacted to free up context")
        case "api_retry":
            return .notice("Retrying after an API error…")
        case "model_fallback":
            return .notice("Switched to a fallback model")
        default:
            return .ignored
        }
    }

    private static func streamEvent(_ json: JSONValue) -> [AgentEvent] {
        guard let event = json["event"], event["type"]?.string == "content_block_delta", let delta = event["delta"] else { return [] }
        switch delta["type"]?.string {
        case "text_delta":
            return [.assistantDelta(messageID: json["api_message_id"]?.string, text: delta["text"]?.string ?? "")]
        case "thinking_delta":
            return [.thinkingDelta(text: delta["thinking"]?.string ?? "")]
        default:
            return []
        }
    }

    private static func assistant(_ json: JSONValue) -> [AgentEvent] {
        let message = json["message"]
        let messageID = message?["id"]?.string
        return (message?["content"]?.array ?? []).compactMap { block in
            switch block["type"]?.string {
            case "text":
                return .assistantText(messageID: messageID, text: block["text"]?.string ?? "")
            case "tool_use":
                return .toolCall(id: block["id"]?.string ?? UUID().uuidString, name: block["name"]?.string ?? "Tool",
                                 input: block["input"] ?? .object([:]))
            default:
                return nil
            }
        }
    }

    private static func toolResults(_ json: JSONValue) -> [AgentEvent] {
        (json["message"]?["content"]?.array ?? []).compactMap { block in
            guard block["type"]?.string == "tool_result", let id = block["tool_use_id"]?.string else { return nil }
            return .toolResult(id: id, text: block["content"]?.plainText ?? "", isError: block["is_error"]?.bool ?? false)
        }
    }

    private static func controlRequest(_ json: JSONValue) -> AgentEvent {
        guard let request = json["request"], request["subtype"]?.string == "can_use_tool",
              let requestID = json["request_id"]?.string else { return .ignored }
        let toolName = request["tool_name"]?.string ?? "Tool"
        let input = request["input"] ?? .object([:])
        return .permission(PermissionRequest(
            requestID: requestID, toolName: toolName,
            displayName: request["display_name"]?.string ?? toolName, input: input,
            summary: ToolSummary.describe(name: toolName, input: input).detail ?? request["description"]?.string ?? "",
            suggestions: request["permission_suggestions"], toolUseID: request["tool_use_id"]?.string))
    }

    private static func controlResponse(_ json: JSONValue) -> AgentEvent {
        let response = json["response"]
        return .controlResponse(requestID: response?["request_id"]?.string ?? "",
                                succeeded: response?["subtype"]?.string == "success",
                                payload: response?["response"] ?? response?["error"] ?? .null)
    }

    private static func result(_ json: JSONValue) -> AgentEvent {
        let isError = json["is_error"]?.bool ?? (json["subtype"]?.string != "success")
        var text = json["result"]?.string ?? ""
        if isError, text.isEmpty {
            text = json["errors"]?.plainText ?? json["subtype"]?.string ?? "The turn ended with an error"
        }
        return .turnFinished(TurnOutcome(isError: isError, text: text,
                                         costUSD: json["total_cost_usd"]?.double ?? 0,
                                         durationSeconds: (json["duration_ms"]?.double ?? 0) / 1000))
    }

    private static func rateLimit(_ json: JSONValue) -> AgentEvent {
        let info = json["rate_limit_info"]
        let windows = info?["unifiedWindows"]
        return .rateLimit(RateLimitSnapshot(
            fiveHour: windows?["five_hour"]?["utilization"]?.double,
            sevenDay: windows?["seven_day"]?["utilization"]?.double,
            resetsAt: info?["resetsAt"]?.double.map { Date(timeIntervalSince1970: $0) }))
    }
}
