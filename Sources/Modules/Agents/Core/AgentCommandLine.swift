import Foundation

public struct AgentCommandLine: Sendable, Equatable {
    public enum Session: Sendable, Equatable {
        case start(String)
        case resume(String)
    }

    public var executable: String
    public var session: Session
    public var options: LaunchOptions

    public init(executable: String, session: Session, options: LaunchOptions) {
        self.executable = executable
        self.session = session
        self.options = options
    }

    public var arguments: [String] {
        var arguments = [
            "-p",
            "--input-format", "stream-json",
            "--output-format", "stream-json",
            "--verbose",
            "--include-partial-messages",
            "--permission-prompt-tool", "stdio",
            "--permission-mode", options.permissionMode.rawValue,
            "--model", options.model,
            "--settings", options.flagSettings.jsonLine,
        ]
        switch session {
        case .start(let id): arguments += ["--session-id", id]
        case .resume(let id): arguments += ["--resume", id]
        }
        return arguments
    }

    public static let forbiddenFlags: Set<String> = ["--bare", "--dangerously-skip-permissions"]
}

public enum AgentMessage {
    public static func user(_ text: String, images: [EncodedImage] = []) -> JSONValue {
        let content: JSONValue
        if images.isEmpty {
            content = .string(text)
        } else {
            var blocks: [JSONValue] = images.map { image in
                .object(["type": .string("image"),
                         "source": .object(["type": .string("base64"), "media_type": .string(image.mediaType), "data": .string(image.base64)])])
            }
            if !text.isEmpty { blocks.append(.object(["type": .string("text"), "text": .string(text)])) }
            content = .array(blocks)
        }
        return .object([
            "type": .string("user"),
            "message": .object(["role": .string("user"), "content": content]),
            "parent_tool_use_id": .null,
            "session_id": .string(""),
        ])
    }

    public static func control(_ requestID: String, _ request: [String: JSONValue]) -> JSONValue {
        .object(["type": .string("control_request"), "request_id": .string(requestID), "request": .object(request)])
    }

    public static func initialize(_ requestID: String) -> JSONValue {
        control(requestID, ["subtype": .string("initialize")])
    }

    public static func listModels(_ requestID: String) -> JSONValue {
        control(requestID, ["subtype": .string("list_models")])
    }

    public static func getSettings(_ requestID: String) -> JSONValue {
        control(requestID, ["subtype": .string("get_settings")])
    }

    public static func interrupt(_ requestID: String) -> JSONValue {
        control(requestID, ["subtype": .string("interrupt")])
    }

    public static func setModel(_ requestID: String, _ model: String) -> JSONValue {
        control(requestID, ["subtype": .string("set_model"), "model": .string(model)])
    }

    public static func setPermissionMode(_ requestID: String, _ mode: AgentPermissionMode) -> JSONValue {
        control(requestID, ["subtype": .string("set_permission_mode"), "mode": .string(mode.rawValue)])
    }

    public static func allow(_ requestID: String, input: JSONValue, rememberedRules: JSONValue? = nil) -> JSONValue {
        var decision: [String: JSONValue] = ["behavior": .string("allow"), "updatedInput": input]
        if let rememberedRules { decision["updatedPermissions"] = rememberedRules }
        return response(requestID, .object(decision))
    }

    public static func deny(_ requestID: String, message: String) -> JSONValue {
        response(requestID, .object(["behavior": .string("deny"), "message": .string(message)]))
    }

    private static func response(_ requestID: String, _ payload: JSONValue) -> JSONValue {
        .object([
            "type": .string("control_response"),
            "response": .object([
                "subtype": .string("success"),
                "request_id": .string(requestID),
                "response": payload,
            ]),
        ])
    }
}
