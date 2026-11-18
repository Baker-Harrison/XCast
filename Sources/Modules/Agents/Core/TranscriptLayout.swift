import Foundation

public enum StepItem: Sendable, Equatable, Identifiable {
    case tool(ToolEntry)
    case decision(PermissionRequest, PermissionResolution)

    public var id: String {
        switch self {
        case .tool(let tool): "tool:\(tool.id)"
        case .decision(let request, _): "decision:\(request.requestID)"
        }
    }
}

public enum TranscriptBlock: Sendable, Equatable, Identifiable {
    case user(id: String, text: String, attachments: [AgentAttachment])
    case assistant(id: String, text: String, isStreaming: Bool)
    case steps(id: String, items: [StepItem])
    case notice(id: String, text: String, isError: Bool)

    public var id: String {
        switch self {
        case .user(let id, _, _), .assistant(let id, _, _), .steps(let id, _), .notice(let id, _, _): id
        }
    }
}

public enum TranscriptLayout {
    public static func blocks(_ entries: [TranscriptEntry]) -> [TranscriptBlock] {
        var blocks: [TranscriptBlock] = []
        var steps: [StepItem] = []
        var stepsID: String?

        func flush() {
            if let stepsID, !steps.isEmpty { blocks.append(.steps(id: stepsID, items: steps)) }
            steps = []
            stepsID = nil
        }

        func addStep(_ item: StepItem, entryID: String) {
            if stepsID == nil { stepsID = "steps:\(entryID)" }
            steps.append(item)
        }

        for entry in entries {
            switch entry.kind {
            case .user(let text, let attachments):
                flush()
                blocks.append(.user(id: entry.id, text: text, attachments: attachments))
            case .assistant(let text, _, let streaming):
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                flush()
                blocks.append(.assistant(id: entry.id, text: text, isStreaming: streaming))
            case .tool(let tool):
                addStep(.tool(tool), entryID: entry.id)
            case .permission(let request, let resolution):
                if let resolution { addStep(.decision(request, resolution), entryID: entry.id) }
            case .notice(let text, let isError):
                flush()
                blocks.append(.notice(id: entry.id, text: text, isError: isError))
            case .finished(let outcome):
                flush()
                if outcome.isError { blocks.append(.notice(id: entry.id, text: outcome.text, isError: true)) }
            }
        }
        flush()
        return blocks
    }

    public static func summary(of items: [StepItem]) -> String {
        let tools = items.compactMap { item -> ToolEntry? in
            if case .tool(let tool) = item { return tool }
            return nil
        }
        var reads = 0, commands = 0, web = 0, agents = 0, other = 0
        var edited: [String] = []
        for tool in tools {
            switch tool.name {
            case "Read", "Grep", "Glob", "LS": reads += 1
            case "Bash": commands += 1
            case "Edit", "Write", "MultiEdit", "NotebookEdit":
                let name = ToolSummary.touchedPath(name: tool.name, input: tool.input).map { URL(fileURLWithPath: $0).lastPathComponent } ?? "a file"
                if !edited.contains(name) { edited.append(name) }
            case "WebSearch", "WebFetch": web += 1
            case "Task", "Agent", "Workflow": agents += 1
            default: other += 1
            }
        }
        var parts: [String] = []
        if !edited.isEmpty {
            parts.append(edited.count <= 2 ? "Edited " + edited.joined(separator: ", ") : "Edited \(edited.count) files")
        }
        if commands > 0 { parts.append(count(commands, "command", verb: "Ran")) }
        if reads > 0 { parts.append(count(reads, "file", verb: "Explored")) }
        if web > 0 { parts.append(count(web, "web lookup", verb: "Made")) }
        if agents > 0 { parts.append(count(agents, "subagent", verb: "Started")) }
        if other > 0 { parts.append(count(other, "other step", verb: "Took")) }
        let decisions = items.count - tools.count
        if decisions > 0 { parts.append(count(decisions, "permission", verb: "Answered")) }
        guard let first = parts.first else { return "Working" }
        return ([first] + parts.dropFirst().map { $0.prefix(1).lowercased() + $0.dropFirst() }).joined(separator: ", ")
    }

    private static func count(_ value: Int, _ noun: String, verb: String) -> String {
        "\(verb) \(value) \(noun)\(value == 1 ? "" : "s")"
    }
}
