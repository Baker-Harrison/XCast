import AppKit
import SwiftUI

enum AgentTheme {
    static let claude = Color(red: 0.85, green: 0.47, blue: 0.34)
    static let accent = Color(red: 0.36, green: 0.40, blue: 0.95)
    static let surface = Color(nsColor: .controlBackgroundColor)
    static let raised = Color(nsColor: .underPageBackgroundColor)
    static let hairline = Color.primary.opacity(0.09)
    static let subtle = Color.primary.opacity(0.05)
    static let codeBackground = Color.primary.opacity(0.06)

    static func color(for attention: Attention) -> Color {
        switch attention {
        case .needsYou: .orange
        case .review: accent
        case .working: .green
        case .recent: .secondary
        case .done: .secondary
        case .archived: .secondary
        }
    }
}

struct ClaudeMark: View {
    var size: CGFloat = 16

    var body: some View {
        Canvas { context, canvas in
            let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
            let rays = 11
            for index in 0..<rays {
                let angle = Double(index) / Double(rays) * 2 * .pi + .pi / 2
                let length = canvas.width * (index.isMultiple(of: 2) ? 0.5 : 0.42)
                var path = Path()
                path.move(to: CGPoint(x: center.x + cos(angle) * canvas.width * 0.08, y: center.y + sin(angle) * canvas.width * 0.08))
                path.addLine(to: CGPoint(x: center.x + cos(angle) * length, y: center.y + sin(angle) * length))
                context.stroke(path, with: .color(AgentTheme.claude), style: StrokeStyle(lineWidth: canvas.width * 0.11, lineCap: .round))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct MarkdownText: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(MarkdownBlocks.split(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .paragraph(let paragraph):
                    Text(Self.inline(paragraph))
                        .font(.system(size: 13.5))
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                case .heading(let heading):
                    Text(Self.inline(heading))
                        .font(.system(size: 14.5, weight: .semibold))
                        .textSelection(.enabled)
                case .code(_, let code):
                    CodeBlock(text: code)
                case .table(let header, let rows):
                    MarkdownTable(header: header, rows: rows)
                case .list(let items):
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(item.marker).font(.system(size: 13.5)).foregroundStyle(.secondary)
                                Text(Self.inline(item.text))
                                    .font(.system(size: 13.5))
                                    .lineSpacing(3)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
    }

    static func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

struct MarkdownTable: View {
    let header: [String]
    let rows: [[String]]

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 6) {
            GridRow {
                ForEach(Array(header.enumerated()), id: \.offset) { _, title in
                    Text(MarkdownText.inline(title)).font(.system(size: 12.5, weight: .semibold))
                }
            }
            Divider().gridCellUnsizedAxes(.horizontal)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, value in
                        Text(MarkdownText.inline(value))
                            .font(.system(size: 12.5))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .textSelection(.enabled)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(AgentTheme.codeBackground))
    }
}

struct CodeBlock: View {
    let text: String
    var maxLines: Int? = nil

    private var shown: String {
        guard let maxLines else { return text }
        let lines = text.components(separatedBy: "\n")
        guard lines.count > maxLines else { return text }
        return lines.prefix(maxLines).joined(separator: "\n") + "\n… \(lines.count - maxLines) more lines"
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Text(shown)
                .font(.system(size: 12, design: .monospaced))
                .textSelection(.enabled)
                .padding(10)
                .fixedSize(horizontal: true, vertical: true)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(AgentTheme.codeBackground))
        .overlay(alignment: .topTrailing) {
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            } label: {
                Image(systemName: "doc.on.doc").font(.system(size: 10))
            }
            .buttonStyle(.borderless)
            .padding(6)
            .help("Copy")
        }
    }
}

extension Date {
    var agentRelative: String {
        let seconds = Date().timeIntervalSince(self)
        if seconds < 60 { return "now" }
        if seconds < 3600 { return "\(Int(seconds / 60))m" }
        if seconds < 86_400 { return "\(Int(seconds / 3600))h" }
        if seconds < 86_400 * 7 { return "\(Int(seconds / 86_400))d" }
        return formatted(.dateTime.month(.abbreviated).day())
    }
}
