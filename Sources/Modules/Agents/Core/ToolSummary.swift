import Foundation

public struct ToolSummary: Sendable, Equatable {
    public var title: String
    public var detail: String?
    public var symbol: String

    public static func describe(name: String, input: JSONValue) -> ToolSummary {
        let path = (input["file_path"] ?? input["notebook_path"] ?? input["path"])?.string.map(Self.shortPath)
        switch name {
        case "Bash":
            return ToolSummary(title: "Ran command", detail: input["command"]?.string, symbol: "terminal")
        case "Read":
            return ToolSummary(title: "Read", detail: path, symbol: "doc.text")
        case "Write":
            return ToolSummary(title: "Created", detail: path, symbol: "doc.badge.plus")
        case "Edit", "MultiEdit", "NotebookEdit":
            return ToolSummary(title: "Edited", detail: path, symbol: "pencil")
        case "Grep":
            return ToolSummary(title: "Searched for", detail: input["pattern"]?.string, symbol: "magnifyingglass")
        case "Glob":
            return ToolSummary(title: "Listed files", detail: input["pattern"]?.string, symbol: "folder")
        case "WebSearch":
            return ToolSummary(title: "Searched the web", detail: input["query"]?.string, symbol: "globe")
        case "WebFetch":
            return ToolSummary(title: "Fetched", detail: input["url"]?.string, symbol: "globe")
        case "Task", "Agent":
            return ToolSummary(title: "Started a subagent", detail: input["description"]?.string, symbol: "person.2")
        case "Workflow":
            return ToolSummary(title: "Ran a workflow", detail: input["description"]?.string ?? input["name"]?.string,
                               symbol: "point.3.connected.trianglepath.dotted")
        case "TodoWrite":
            return ToolSummary(title: "Updated the plan", detail: nil, symbol: "checklist")
        case "AskUserQuestion":
            return ToolSummary(title: "Asked you", detail: AgentQuestion.parse(input).first?.question, symbol: "questionmark.bubble")
        case "Skill":
            return ToolSummary(title: "Used skill", detail: input["skill"]?.string, symbol: "sparkles")
        default:
            return ToolSummary(title: name, detail: path ?? input["description"]?.string, symbol: "wrench.and.screwdriver")
        }
    }

    public static func shortPath(_ path: String) -> String {
        (path as NSString).abbreviatingWithTildeInPath
    }

    public static func touchedPath(name: String, input: JSONValue) -> String? {
        guard ["Write", "Edit", "MultiEdit", "NotebookEdit"].contains(name) else { return nil }
        return (input["file_path"] ?? input["notebook_path"])?.string
    }
}

public struct AgentQuestion: Sendable, Equatable, Identifiable {
    public var question: String
    public var header: String
    public var options: [(label: String, description: String)]
    public var multiSelect: Bool

    public var id: String { question }

    public static func == (lhs: AgentQuestion, rhs: AgentQuestion) -> Bool {
        lhs.question == rhs.question && lhs.header == rhs.header && lhs.multiSelect == rhs.multiSelect
            && lhs.options.map(\.label) == rhs.options.map(\.label)
    }

    public static func parse(_ input: JSONValue) -> [AgentQuestion] {
        (input["questions"]?.array ?? []).compactMap { entry in
            guard let question = entry["question"]?.string else { return nil }
            let options = (entry["options"]?.array ?? []).compactMap { option -> (label: String, description: String)? in
                guard let label = option["label"]?.string else { return nil }
                return (label: label, description: option["description"]?.string ?? "")
            }
            return AgentQuestion(question: question, header: entry["header"]?.string ?? "", options: options,
                                 multiSelect: entry["multiSelect"]?.bool ?? false)
        }
    }

    public static func answering(_ input: JSONValue, with answers: [String: String]) -> JSONValue {
        guard var object = input.object else { return input }
        object["answers"] = .object(answers.mapValues { .string($0) })
        return .object(object)
    }
}
