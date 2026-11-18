import SwiftUI

struct UserMessageRow: View {
    let text: String

    var body: some View {
        HStack {
            Spacer(minLength: 80)
            Text(text)
                .font(.system(size: 13.5))
                .textSelection(.enabled)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AgentTheme.subtle))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AgentTheme.hairline))
        }
    }
}

struct AssistantMessageRow: View {
    let text: String
    let isStreaming: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            MarkdownText(text: text)
            if isStreaming {
                Circle().fill(AgentTheme.claude).frame(width: 7, height: 7).opacity(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ToolCallRow: View {
    let tool: ToolEntry
    @State private var isExpanded = false

    var body: some View {
        let summary = tool.summary
        VStack(alignment: .leading, spacing: 8) {
            Button { isExpanded.toggle() } label: {
                HStack(spacing: 8) {
                    Image(systemName: summary.symbol)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .frame(width: 16)
                    Text(summary.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.secondary)
                    if let detail = summary.detail {
                        Text(detail)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.primary.opacity(0.8))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    if tool.subagentSteps > 0 {
                        Text("\(tool.subagentSteps) steps").font(.system(size: 11)).foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 4)
                    status
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel([summary.title, summary.detail].compactMap { $0 }.joined(separator: " "))
            if isExpanded {
                ToolDetailView(tool: tool).padding(.leading, 24)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(isExpanded ? AgentTheme.subtle : .clear))
    }

    @ViewBuilder
    private var status: some View {
        if !tool.isFinished {
            ProgressView().controlSize(.mini)
        } else if tool.isError {
            Image(systemName: "xmark.circle.fill").foregroundStyle(.red).font(.system(size: 11))
        } else {
            Image(systemName: "checkmark").foregroundStyle(.green).font(.system(size: 10, weight: .bold))
        }
    }
}

struct ToolDetailView: View {
    let tool: ToolEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch tool.name {
            case "Edit", "MultiEdit":
                DiffView(old: tool.input["old_string"]?.string ?? "", new: tool.input["new_string"]?.string ?? "")
            case "Write":
                CodeBlock(text: String((tool.input["content"]?.string ?? "").prefix(6000)), maxLines: 30)
            case "Bash":
                CodeBlock(text: tool.input["command"]?.string ?? "", maxLines: 7)
            default:
                CodeBlock(text: String(tool.input.jsonLine.prefix(3000)), maxLines: 10)
            }
            if let result = tool.result, !result.isEmpty, tool.name != "Write" || tool.isError {
                Text(tool.isError ? "Error" : "Output").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                CodeBlock(text: String(result.prefix(8000)), maxLines: 30)
            }
        }
    }
}

struct DiffView: View {
    let old: String
    let new: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line.text)
                    .font(.system(size: 11.5, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .background(line.added ? Color.green.opacity(0.14) : Color.red.opacity(0.14))
            }
        }
        .textSelection(.enabled)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var lines: [(text: String, added: Bool)] {
        let removed = old.isEmpty ? [] : old.components(separatedBy: "\n").prefix(80).map { (text: "- " + $0, added: false) }
        let added = new.components(separatedBy: "\n").prefix(80).map { (text: "+ " + $0, added: true) }
        return removed + added
    }
}

struct NoticeRow: View {
    let text: String
    let isError: Bool

    var body: some View {
        Label(text, systemImage: isError ? "exclamationmark.triangle.fill" : "info.circle")
            .font(.system(size: 12))
            .foregroundStyle(isError ? Color.red : Color.secondary)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
    }
}

struct TurnFooterRow: View {
    let outcome: TurnOutcome

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: outcome.isError ? "xmark.octagon" : "checkmark.circle")
            Text(outcome.isError ? "Stopped with an error" : "Finished")
            if outcome.durationSeconds > 0 { Text("· \(Self.duration(outcome.durationSeconds))") }
        }
        .font(.system(size: 11))
        .foregroundStyle(outcome.isError ? Color.red.opacity(0.8) : Color.secondary.opacity(0.8))
        .padding(.horizontal, 10)
    }

    static func duration(_ seconds: Double) -> String {
        seconds < 60 ? "\(Int(seconds.rounded()))s" : "\(Int(seconds / 60))m \(Int(seconds.truncatingRemainder(dividingBy: 60)))s"
    }
}
