import SwiftUI

struct AgentDeckView: View {
    @ObservedObject var deck: AgentDeck

    var body: some View {
        Group {
            switch deck.mode {
            case .home, .folders:
                DeckHomeView(deck: deck)
            case .thread(let id):
                if let session = deck.store.session(for: id) {
                    DeckThreadView(deck: deck, session: session, threadID: id).id(id)
                } else {
                    DeckHomeView(deck: deck)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeOut(duration: 0.16), value: deck.mode)
    }
}

struct DeckHomeView: View {
    @ObservedObject var deck: AgentDeck
    @State private var promptHeight: CGFloat = 26
    @FocusState private var folderFieldFocused: Bool

    private var store: AgentStore { deck.store }

    var body: some View {
        VStack(spacing: 0) {
            promptBar
            Divider().opacity(0.6)
            HStack(spacing: 0) {
                DeckList(deck: deck)
                    .frame(width: 430)
                Divider().opacity(0.6)
                DeckPreview(deck: deck)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var promptBar: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if deck.mode == .folders {
                    Image(systemName: "folder.fill").font(.system(size: 18)).foregroundStyle(AgentTheme.claude)
                } else {
                    SpinningMark(size: 20, isSpinning: store.runningCount > 0)
                }
            }
            .frame(width: 24, height: 26)
            VStack(alignment: .leading, spacing: 10) {
                if deck.mode == .folders {
                    TextField("Type a folder — ~/Developer/… or a project name", text: $deck.folderQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 19))
                        .focused($folderFieldFocused)
                        .onAppear { folderFieldFocused = true }
                        .onChange(of: deck.focusRequest) { folderFieldFocused = true }
                        .frame(height: 26)
                    HStack(spacing: 10) {
                        hint("Tab", "complete")
                        hint("↵", "choose")
                        hint("esc", "back")
                    }
                } else {
                    ZStack(alignment: .topLeading) {
                        if deck.prompt.isEmpty {
                            Text("Ask Claude to build, fix or explain — or search your threads")
                                .font(.system(size: 19))
                                .foregroundStyle(.tertiary)
                                .allowsHitTesting(false)
                        }
                        ComposerTextView(text: $deck.prompt, height: $promptHeight, focusRequest: deck.focusRequest,
                                         onSubmit: { deck.activate(deck.selectedRow) }, font: .systemFont(ofSize: 19),
                                         minimumHeight: 26)
                            .frame(height: promptHeight)
                    }
                    HStack(spacing: 8) {
                        FolderChip(folder: deck.folder) { deck.showFolders() }
                        OptionsChip(options: $deck.options, catalog: store.catalog, preferences: store.preferences,
                                    isOpen: $deck.isPickerOpen)
                        Spacer()
                        if !deck.prompt.trimmingCharacters(in: .whitespaces).isEmpty {
                            hint("⌘↵", "new thread")
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 14)
    }

    private func hint(_ keys: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            Keycap(text: keys)
            Text(label).font(.system(size: 11.5)).foregroundStyle(.secondary)
        }
    }
}

struct DeckList: View {
    @ObservedObject var deck: AgentDeck

    var body: some View {
        let rows = deck.rows
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    if let banner = availabilityBanner { banner }
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        DeckRowView(row: row, deck: deck, isSelected: deck.selection == index)
                            .id(row.id)
                            .onTapGesture {
                                deck.selection = index
                                deck.activate(row)
                            }
                    }
                    if rows.isEmpty { emptyState }
                }
                .padding(8)
            }
            .onChange(of: deck.selection) {
                guard let selection = deck.selection, rows.indices.contains(selection) else { return }
                proxy.scrollTo(rows[selection].id)
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(deck.mode == .folders ? (deck.folderQuery.isEmpty ? "No recent folders yet" : "No folders match") : "Your desk is clear")
                .font(.system(size: 14, weight: .semibold))
            Text(deck.mode == .folders ? "Start with / or ~ to type any path." : "Type what you want built and press ↵. Threads that need you will gather here.")
                .font(.system(size: 12.5)).foregroundStyle(.secondary)
        }
        .padding(16)
    }

    private var availabilityBanner: AnyView? {
        let text: String
        switch deck.store.availability {
        case .notInstalled: text = "Claude Code isn't installed. Get it from claude.com/code."
        case .loggedOut: text = "Claude Code is signed out. Run claude in Terminal to sign in."
        case .ready, .checking: return nil
        }
        return AnyView(Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.system(size: 12)).foregroundStyle(.orange).padding(10))
    }
}
