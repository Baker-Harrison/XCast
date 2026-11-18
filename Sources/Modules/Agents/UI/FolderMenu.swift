import SwiftUI

struct FolderMenu: View {
    @ObservedObject var store: AgentStore
    let current: String?
    let choose: (String) -> Void
    @State private var query = ""
    @State private var highlighted = 0
    @FocusState private var focused: Bool

    private var suggestions: [FolderSuggestion] { store.folderSuggestions(for: query) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "folder").foregroundStyle(.secondary)
                TextField("Type a path or project name", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .focused($focused)
                    .onSubmit(chooseHighlighted)
                    .onKeyPress(.downArrow) { move(1); return .handled }
                    .onKeyPress(.upArrow) { move(-1); return .handled }
                    .onKeyPress(.tab) { complete(); return .handled }
                    .onChange(of: query) { highlighted = 0 }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, folder in
                            if index == 0 || suggestions[index - 1].kind != folder.kind {
                                Text(Self.title(folder.kind).uppercased())
                                    .font(.system(size: 10, weight: .semibold)).tracking(0.5).foregroundStyle(.tertiary)
                                    .padding(.horizontal, 8).padding(.top, index == 0 ? 2 : 8).padding(.bottom, 2)
                            }
                            row(folder, isHighlighted: index == highlighted).id(folder.id)
                        }
                        if suggestions.isEmpty {
                            Text(query.isEmpty ? "Type a path like ~/Developer/…" : "No folders match. Start with / or ~ to type any path.")
                                .font(.system(size: 12)).foregroundStyle(.secondary).padding(10)
                        }
                    }
                    .padding(6)
                }
                .onChange(of: highlighted) {
                    if suggestions.indices.contains(highlighted) { proxy.scrollTo(suggestions[highlighted].id) }
                }
            }
            Divider()
            HStack(spacing: 10) {
                hint("↑↓", "move"); hint("Tab", "complete"); hint("↵", "choose")
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
        }
        .frame(width: 400, height: 340)
        .onAppear { focused = true }
    }

    private func hint(_ keys: String, _ label: String) -> some View {
        HStack(spacing: 4) { Keycap(text: keys); Text(label).font(.system(size: 11)).foregroundStyle(.tertiary) }
    }

    private func row(_ folder: FolderSuggestion, isHighlighted: Bool) -> some View {
        Button { choose(folder.path) } label: {
            HStack(spacing: 8) {
                Image(systemName: folder.kind == .repository ? "arrow.triangle.branch" : (folder.kind == .recent ? "clock" : "folder"))
                    .font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 16)
                Text(folder.name).font(.system(size: 13))
                Text(folder.displayPath).font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.head)
                Spacer(minLength: 4)
                if folder.path == current { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(AgentTheme.accent) }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(isHighlighted ? AgentTheme.accent.opacity(0.18) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    static func title(_ kind: FolderSuggestion.Kind) -> String {
        switch kind {
        case .recent: "Recent"
        case .repository: "Projects"
        case .directory: "Folders"
        case .typed: "This folder"
        }
    }

    private func move(_ offset: Int) {
        guard !suggestions.isEmpty else { return }
        highlighted = min(max(highlighted + offset, 0), suggestions.count - 1)
    }

    private func complete() {
        guard suggestions.indices.contains(highlighted) else { return }
        query = store.completion(for: query, suggestion: suggestions[highlighted])
    }

    private func chooseHighlighted() {
        if suggestions.indices.contains(highlighted) { return choose(suggestions[highlighted].path) }
        let path = store.expandPath(query)
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue { choose(path) }
    }
}

struct SuggestionList: View {
    @ObservedObject var surface: AgentSurface

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 1) {
                        ForEach(Array(surface.suggestions.enumerated()), id: \.element.id) { index, suggestion in
                            row(suggestion, isSelected: index == surface.suggestionIndex)
                                .id(suggestion.id)
                                .onTapGesture { surface.accept(suggestion) }
                        }
                    }
                    .padding(5)
                }
                .onChange(of: surface.suggestionIndex) {
                    if surface.suggestions.indices.contains(surface.suggestionIndex) {
                        proxy.scrollTo(surface.suggestions[surface.suggestionIndex].id)
                    }
                }
            }
            .frame(maxHeight: 236)
            .fixedSize(horizontal: false, vertical: true)
        }
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AgentTheme.hairline))
        .shadow(color: .black.opacity(0.2), radius: 14, y: 6)
    }

    private func row(_ suggestion: ComposerSuggestion, isSelected: Bool) -> some View {
        HStack(spacing: 10) {
            switch suggestion {
            case .command(let command):
                Image(systemName: command.isSkill ? "sparkles" : "slash.circle")
                    .font(.system(size: 12)).foregroundStyle(command.isSkill ? AgentTheme.claude : .secondary).frame(width: 16)
                Text("/" + command.name).font(.system(size: 13, weight: .medium)).lineLimit(1).layoutPriority(1)
                if !command.argumentHint.isEmpty {
                    Text(command.argumentHint).font(.system(size: 11.5)).foregroundStyle(.tertiary).lineLimit(1)
                }
                Text(command.cleanSummary).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
            case .file(let path):
                Image(systemName: "doc.text").font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 16)
                Text((path as NSString).lastPathComponent).font(.system(size: 13, weight: .medium)).lineLimit(1).layoutPriority(1)
                Text((path as NSString).deletingLastPathComponent).font(.system(size: 11.5)).foregroundStyle(.tertiary)
                    .lineLimit(1).truncationMode(.head)
            }
            Spacer(minLength: 4)
            if isSelected { Keycap(text: "↵") }
        }
        .padding(.horizontal, 9).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(isSelected ? AgentTheme.accent.opacity(0.18) : .clear))
        .contentShape(Rectangle())
    }
}
