import SwiftUI

struct PermissionCard: View {
    let request: PermissionRequest
    let resolution: PermissionResolution?
    let respond: (PermissionAnswer) -> Void

    var body: some View {
        if let resolution {
            Label("\(resolution.title): \(request.displayName) \(request.summary)", systemImage: resolution == .denied ? "hand.raised.slash" : "checkmark.shield")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, 10)
        } else if request.isQuestion {
            QuestionCard(request: request, respond: respond)
        } else {
            pending
        }
    }

    private var pending: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Claude wants to use \(request.displayName)", systemImage: "hand.raised.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.orange)
            if !request.summary.isEmpty {
                CodeBlock(text: request.summary, maxLines: 8)
            }
            if request.toolName == "Edit" || request.toolName == "MultiEdit" {
                DiffView(old: request.input["old_string"]?.string ?? "", new: request.input["new_string"]?.string ?? "")
            }
            HStack(spacing: 8) {
                Button("Deny") { respond(.deny("The user denied this action.")) }
                    .keyboardShortcut(.escape, modifiers: .command)
                Spacer()
                if request.suggestions?.array?.isEmpty == false {
                    Button("Always Allow") { respond(.allowAlways) }
                }
                Button("Allow") { respond(.allow) }
                    .keyboardShortcut(.return, modifiers: [.command, .shift])
                    .buttonStyle(.borderedProminent)
            }
            .controlSize(.regular)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.orange.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.orange.opacity(0.45)))
    }
}

struct QuestionCard: View {
    let request: PermissionRequest
    let respond: (PermissionAnswer) -> Void
    @State private var choices: [String: Set<String>] = [:]
    @State private var custom: [String: String] = [:]

    private var questions: [AgentQuestion] { AgentQuestion.parse(request.input) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Claude has a question", systemImage: "questionmark.bubble.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AgentTheme.accent)
            ForEach(questions) { question in
                VStack(alignment: .leading, spacing: 6) {
                    Text(question.question).font(.system(size: 13.5, weight: .medium))
                    ForEach(question.options, id: \.label) { option in
                        optionButton(question, option.label, option.description)
                    }
                    TextField("Other…", text: Binding(get: { custom[question.question] ?? "" },
                                                     set: { custom[question.question] = $0 }))
                        .textFieldStyle(.roundedBorder)
                }
            }
            HStack {
                Button("Skip") { respond(.deny("The user chose not to answer.")) }
                Spacer()
                Button("Answer") { respond(.answers(answers)) }
                    .buttonStyle(.borderedProminent)
                    .disabled(answers.count < questions.count)
                    .keyboardShortcut(.return, modifiers: [.command, .shift])
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AgentTheme.accent.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AgentTheme.accent.opacity(0.4)))
    }

    private func optionButton(_ question: AgentQuestion, _ label: String, _ detail: String) -> some View {
        let selected = choices[question.question]?.contains(label) == true
        return Button {
            var set = choices[question.question] ?? []
            if question.multiSelect {
                if selected { set.remove(label) } else { set.insert(label) }
            } else {
                set = [label]
            }
            choices[question.question] = set
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: selected ? (question.multiSelect ? "checkmark.square.fill" : "largecircle.fill.circle")
                                           : (question.multiSelect ? "square" : "circle"))
                    .foregroundStyle(selected ? AgentTheme.accent : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(.system(size: 13))
                    if !detail.isEmpty { Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary) }
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var answers: [String: String] {
        var result: [String: String] = [:]
        for question in questions {
            let typed = (custom[question.question] ?? "").trimmingCharacters(in: .whitespaces)
            let picked = question.options.map(\.label).filter { choices[question.question]?.contains($0) == true }
            let all = picked + (typed.isEmpty ? [] : [typed])
            if !all.isEmpty { result[question.question] = all.joined(separator: ", ") }
        }
        return result
    }
}
