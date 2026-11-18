import SwiftUI

struct PermissionBar: View {
    let request: PermissionRequest
    let respond: (PermissionAnswer) -> Void

    var body: some View {
        if request.isQuestion {
            QuestionForm(request: request, respond: respond)
        } else {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Allow \(request.displayName)?").font(.system(size: 12.5, weight: .semibold))
                    if !request.summary.isEmpty {
                        Text(request.summary)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                }
                Spacer(minLength: 8)
                Button("Deny") { respond(.deny("The user denied this action.")) }
                    .help("⇧⌘⌫")
                if request.suggestions?.array?.isEmpty == false {
                    Button("Always") { respond(.allowAlways) }
                        .help("Allow this kind of action for the rest of the session")
                }
                Button("Allow") { respond(.allow) }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .help("⇧⌘↵")
            }
            .controlSize(.small)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.orange.opacity(0.1)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.orange.opacity(0.35)))
        }
    }
}

struct QuestionForm: View {
    let request: PermissionRequest
    let respond: (PermissionAnswer) -> Void
    @State private var choices: [String: Set<String>] = [:]
    @State private var custom: [String: String] = [:]

    private var questions: [AgentQuestion] { AgentQuestion.parse(request.input) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(questions) { question in
                VStack(alignment: .leading, spacing: 6) {
                    Text(question.question).font(.system(size: 13, weight: .semibold))
                    FlowChoices(question: question, selected: choices[question.question] ?? []) { label in
                        var set = choices[question.question] ?? []
                        if question.multiSelect {
                            if set.contains(label) { set.remove(label) } else { set.insert(label) }
                        } else {
                            set = [label]
                        }
                        choices[question.question] = set
                    }
                    TextField("Or type your own answer", text: Binding(get: { custom[question.question] ?? "" },
                                                                        set: { custom[question.question] = $0 }))
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(AgentTheme.subtle))
                }
            }
            HStack {
                Button("Skip") { respond(.deny("The user chose not to answer.")) }
                Spacer()
                Button("Answer") { respond(.answers(answers)) }
                    .buttonStyle(.borderedProminent)
                    .disabled(answers.count < questions.count)
            }
            .controlSize(.small)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AgentTheme.accent.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AgentTheme.accent.opacity(0.3)))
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

struct FlowChoices: View {
    let question: AgentQuestion
    let selected: Set<String>
    let toggle: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(question.options, id: \.label) { option in
                Button { toggle(option.label) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: selected.contains(option.label) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected.contains(option.label) ? AgentTheme.accent : .secondary)
                        Text(option.label).font(.system(size: 12.5))
                        if !option.description.isEmpty {
                            Text(option.description).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
