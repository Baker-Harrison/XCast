import SwiftUI

struct TranscriptView: View {
    @ObservedObject var session: AgentSession

    var body: some View {
        let blocks = TranscriptLayout.blocks(session.transcript.entries)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                        view(for: block, isLast: index == blocks.count - 1).id(block.id)
                    }
                    if session.isTurnActive, !lastIsLiveSteps(blocks) {
                        LiveActivity(text: session.transcript.activityLine ?? "Thinking…")
                    }
                    Color.clear.frame(height: 4).id("bottom")
                }
                .frame(maxWidth: 640)
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity)
            }
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
            .onChange(of: signature) { withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo("bottom", anchor: .bottom) } }
        }
    }

    private var signature: String {
        var length = 0
        if case .assistant(let text, _, _) = session.transcript.entries.last?.kind { length = text.count }
        return "\(session.transcript.entries.count)-\(length)-\(session.isTurnActive)"
    }

    private func lastIsLiveSteps(_ blocks: [TranscriptBlock]) -> Bool {
        if case .steps = blocks.last { return session.isTurnActive }
        return false
    }

    @ViewBuilder
    private func view(for block: TranscriptBlock, isLast: Bool) -> some View {
        switch block {
        case .user(_, let text, let attachments):
            UserBubble(text: text, attachments: attachments)
        case .assistant(_, let text, let streaming):
            MarkdownText(text: text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(streaming ? 0.92 : 1)
        case .steps(_, let items):
            StepsRow(items: items, isLive: isLast && session.isTurnActive)
        case .notice(_, let text, let isError):
            Label(text, systemImage: isError ? "exclamationmark.triangle.fill" : "info.circle")
                .font(.system(size: 12))
                .foregroundStyle(isError ? Color.red : Color.secondary)
                .textSelection(.enabled)
        }
    }
}

struct UserBubble: View {
    let text: String
    let attachments: [AgentAttachment]

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if !attachments.isEmpty {
                HStack(spacing: 6) {
                    ForEach(attachments) { attachment in AttachmentChip(attachment: attachment) }
                }
            }
            if !text.isEmpty {
                Text(text)
                    .font(.system(size: 13.5))
                    .lineSpacing(2)
                    .textSelection(.enabled)
                    .padding(.horizontal, 13).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.07)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 70)
    }
}

struct LiveActivity: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            SpinningMark(size: 12, isSpinning: true)
            Text(text).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

struct StepsRow: View {
    let items: [StepItem]
    let isLive: Bool
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(.easeOut(duration: 0.15)) { isExpanded.toggle() } } label: {
                HStack(spacing: 7) {
                    if isLive {
                        SpinningMark(size: 12, isSpinning: true)
                    } else {
                        Image(systemName: hasError ? "exclamationmark.circle" : "checkmark.circle")
                            .font(.system(size: 11)).foregroundStyle(hasError ? Color.orange : Color.secondary)
                    }
                    Text(isLive ? liveLine : TranscriptLayout.summary(of: items))
                        .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isExpanded {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(items) { item in StepLine(item: item) }
                }
                .padding(.leading, 6)
                .overlay(alignment: .leading) { Rectangle().fill(AgentTheme.hairline).frame(width: 1).offset(x: -2) }
            }
        }
    }

    private var hasError: Bool {
        items.contains { item in
            if case .tool(let tool) = item { return tool.isError }
            return false
        }
    }

    private var liveLine: String {
        for item in items.reversed() {
            if case .tool(let tool) = item {
                return [tool.summary.title, tool.summary.detail].compactMap { $0 }.joined(separator: " ")
            }
        }
        return "Working"
    }
}

struct StepLine: View {
    let item: StepItem
    @State private var isOpen = false

    var body: some View {
        switch item {
        case .decision(let request, let resolution):
            Label("\(resolution.title) · \(request.displayName) \(request.summary)", systemImage: "hand.raised")
                .font(.system(size: 11.5)).foregroundStyle(.tertiary).lineLimit(1).padding(.leading, 8)
        case .tool(let tool):
            VStack(alignment: .leading, spacing: 4) {
                Button { isOpen.toggle() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tool.summary.symbol).font(.system(size: 10)).foregroundStyle(.tertiary).frame(width: 14)
                        Text(tool.summary.title).font(.system(size: 11.5)).foregroundStyle(.secondary)
                        Text(tool.summary.detail ?? "").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                        if !tool.isFinished { ProgressView().controlSize(.mini) }
                        if tool.isError { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.red) }
                    }
                    .padding(.leading, 8).padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if isOpen { ToolDetail(tool: tool).padding(.leading, 28) }
            }
        }
    }
}

struct ToolDetail: View {
    let tool: ToolEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch tool.name {
            case "Edit", "MultiEdit":
                DiffView(old: tool.input["old_string"]?.string ?? "", new: tool.input["new_string"]?.string ?? "")
            case "Write":
                CodeBlock(text: String((tool.input["content"]?.string ?? "").prefix(6000)), maxLines: 24)
            case "Bash":
                CodeBlock(text: tool.input["command"]?.string ?? "", maxLines: 6)
            default:
                EmptyView()
            }
            if let result = tool.result, !result.isEmpty, tool.name != "Write" || tool.isError {
                CodeBlock(text: String(result.prefix(8000)), maxLines: 20)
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
                    .font(.system(size: 11, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .background(line.added ? Color.green.opacity(0.13) : Color.red.opacity(0.13))
            }
        }
        .textSelection(.enabled)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private var lines: [(text: String, added: Bool)] {
        let removed = old.isEmpty ? [] : old.components(separatedBy: "\n").prefix(60).map { (text: "- " + $0, added: false) }
        let added = new.components(separatedBy: "\n").prefix(60).map { (text: "+ " + $0, added: true) }
        return removed + added
    }
}
