import SwiftUI

struct NewThreadView: View {
    @ObservedObject var workspace: AgentWorkspace

    private var store: AgentStore { workspace.store }

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            ClaudeMark(size: 34)
            Text("What should Claude work on?").font(.system(size: 22, weight: .semibold))
            if store.availability == .notInstalled {
                availabilityNote("Claude Code isn't installed. Install it from claude.com/code, then reopen this window.")
            } else if store.availability == .loggedOut {
                availabilityNote("Claude Code is signed out. Run `claude` in Terminal and sign in with your Claude account.")
            }
            VStack(alignment: .leading, spacing: 10) {
                folderButton
                ComposerView(draft: workspace.draftBinding(AgentWorkspace.newDraftKey), options: $workspace.newThreadOptions,
                             catalog: store.catalog, preferences: store.preferences, isWorking: false,
                             focusRequest: workspace.composerFocus, warning: nil,
                             onSend: { workspace.sendNewThread() }, onStop: {})
            }
            .frame(maxWidth: 760)
            recentFolders
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 32)
        .onAppear {
            store.refreshAvailability()
            if store.repositories.isEmpty { store.refreshRepositories() }
        }
    }

    private func availabilityNote(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.system(size: 12.5))
            .foregroundStyle(.orange)
            .frame(maxWidth: 760, alignment: .leading)
    }

    private var folderButton: some View {
        Button { workspace.isFolderPickerOpen.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: "folder")
                Text(workspace.newThreadFolder.map { (($0 as NSString).abbreviatingWithTildeInPath) } ?? "Choose a folder")
                    .lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                Text("⌘O").foregroundStyle(.tertiary)
            }
            .font(.system(size: 12.5))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Capsule().fill(AgentTheme.subtle))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $workspace.isFolderPickerOpen, arrowEdge: .bottom) {
            FolderPickerView(store: store) { workspace.chooseFolder($0) }
        }
    }

    private var recentFolders: some View {
        let recents = store.folderSuggestions(for: "").filter { $0.kind == .recent }.prefix(5)
        return HStack(spacing: 8) {
            ForEach(Array(recents)) { folder in
                Button { workspace.chooseFolder(folder.path) } label: {
                    Text(folder.name)
                        .font(.system(size: 12))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().strokeBorder(folder.path == workspace.newThreadFolder ? AgentTheme.accent : AgentTheme.hairline))
                }
                .buttonStyle(.plain)
                .help(folder.displayPath)
            }
        }
    }
}

struct FolderPickerView: View {
    @ObservedObject var store: AgentStore
    let choose: (String) -> Void
    @State private var query = ""
    @State private var highlighted = 0
    @FocusState private var focused: Bool

    private var suggestions: [FolderSuggestion] { store.folderSuggestions(for: query) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "folder").foregroundStyle(.secondary)
                TextField("Type a path like ~/Developer/… or a folder name", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .focused($focused)
                    .onSubmit(chooseHighlighted)
                    .onKeyPress(.downArrow) { move(1); return .handled }
                    .onKeyPress(.upArrow) { move(-1); return .handled }
                    .onKeyPress(.tab) { complete(); return .handled }
                    .onChange(of: query) { highlighted = 0 }
            }
            .padding(12)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, folder in
                            if index == 0 || suggestions[index - 1].kind != folder.kind {
                                Text(Self.title(folder.kind)).font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.secondary).padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 2)
                            }
                            row(folder, isHighlighted: index == highlighted).id(folder.id)
                        }
                        if suggestions.isEmpty {
                            Text("No folders match. Start with / or ~ to type a path.")
                                .font(.system(size: 12)).foregroundStyle(.secondary).padding(12)
                        }
                    }
                    .padding(6)
                }
                .onChange(of: highlighted) {
                    if suggestions.indices.contains(highlighted) { proxy.scrollTo(suggestions[highlighted].id) }
                }
            }
            Divider()
            Text("↑↓ to move · Tab to complete · ↵ to choose")
                .font(.system(size: 11)).foregroundStyle(.tertiary).padding(8)
        }
        .frame(width: 480, height: 400)
        .onAppear { focused = true }
    }

    private func row(_ folder: FolderSuggestion, isHighlighted: Bool) -> some View {
        Button { choose(folder.path) } label: {
            HStack(spacing: 8) {
                Image(systemName: folder.kind == .repository ? "arrow.triangle.branch" : (folder.kind == .recent ? "clock" : "folder"))
                    .foregroundStyle(.secondary).frame(width: 16)
                Text(folder.name).font(.system(size: 13))
                Text(folder.displayPath).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                Spacer()
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 6).fill(isHighlighted ? AgentTheme.accent.opacity(0.2) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    static func title(_ kind: FolderSuggestion.Kind) -> String {
        switch kind {
        case .recent: "RECENT"
        case .repository: "REPOSITORIES"
        case .directory: "FOLDERS"
        case .typed: "THIS FOLDER"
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
        if suggestions.indices.contains(highlighted) {
            choose(suggestions[highlighted].path)
        } else {
            let path = store.expandPath(query)
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue { choose(path) }
        }
    }
}
