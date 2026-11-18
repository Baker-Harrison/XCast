import SwiftUI

struct DeckRowView: View {
    let row: DeckRow
    @ObservedObject var deck: AgentDeck
    let isSelected: Bool

    var body: some View {
        switch row {
        case .label(let title, let count):
            HStack(spacing: 6) {
                Text(title.uppercased()).font(.system(size: 10.5, weight: .semibold)).tracking(0.4)
                if let count { Text("\(count)").font(.system(size: 10.5, weight: .medium)).foregroundStyle(.tertiary) }
                Spacer()
            }
            .foregroundStyle(title == Attention.needsYou.title ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.secondary))
            .padding(.horizontal, 10).padding(.top, 12).padding(.bottom, 4)
        case .start(let prompt):
            selectable {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(AgentTheme.accent))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Start a new thread").font(.system(size: 13, weight: .semibold))
                        Text(prompt).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Keycap(text: "⌘↵")
                }
            }
        case .thread(let thread):
            selectable { ThreadRowContent(thread: thread, store: deck.store, isSelected: isSelected) }
        case .folder(let folder):
            selectable {
                HStack(spacing: 10) {
                    Image(systemName: folder.kind == .repository ? "arrow.triangle.branch" : (folder.kind == .recent ? "clock.arrow.circlepath" : "folder"))
                        .foregroundStyle(folder.path == deck.folder ? AgentTheme.claude : .secondary)
                        .frame(width: 18)
                    Text(folder.name).font(.system(size: 13, weight: .medium))
                    Text(folder.displayPath).font(.system(size: 11.5)).foregroundStyle(.tertiary)
                        .lineLimit(1).truncationMode(.head)
                    Spacer(minLength: 6)
                    if folder.path == deck.folder { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(AgentTheme.claude) }
                }
            }
        case .showDone(let count):
            selectable {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle").foregroundStyle(.secondary)
                    Text("\(count) done").font(.system(size: 12.5)).foregroundStyle(.secondary)
                    Spacer()
                    Text("Show").font(.system(size: 11.5)).foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func selectable<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? AgentTheme.accent.opacity(0.2) : .clear)
            )
            .contentShape(Rectangle())
    }
}

struct ThreadRowContent: View {
    let thread: AgentThread
    @ObservedObject var store: AgentStore
    let isSelected: Bool

    var body: some View {
        let attention = AttentionRanking.attention(of: thread, now: Date())
        let activity = thread.state == .running ? store.session(for: thread.id)?.transcript.activityLine : nil
        HStack(alignment: .top, spacing: 10) {
            StatusGlyph(attention: attention, state: thread.state).padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    if thread.isPinned { Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(AgentTheme.claude) }
                    Text(thread.title)
                        .font(.system(size: 13, weight: thread.hasUnseenResult || attention == .needsYou ? .semibold : .regular))
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if isSelected { Keycap(text: "↵") } else {
                        Text(thread.updatedAt.agentRelative).font(.system(size: 11)).foregroundStyle(.tertiary)
                    }
                }
                HStack(spacing: 4) {
                    Text(thread.folderName).foregroundStyle(.secondary)
                    Text("·").foregroundStyle(.tertiary)
                    Text(activity ?? waitingLine ?? thread.lastMessage.replacingOccurrences(of: "\n", with: " "))
                        .foregroundStyle(activity != nil ? AnyShapeStyle(Color.green) : AnyShapeStyle(.tertiary))
                        .lineLimit(1)
                }
                .font(.system(size: 11.5))
            }
        }
        .overlay(alignment: .leading) {
            if attention == .needsYou {
                Capsule().fill(Color.orange).frame(width: 3).padding(.vertical, 2).offset(x: -10)
            }
        }
    }

    private var waitingLine: String? {
        guard thread.state == .waitingForYou else { return nil }
        guard let request = store.session(for: thread.id)?.transcript.pendingPermissions.first else { return "Waiting for you" }
        return request.isQuestion ? "Has a question for you" : "Wants to run \(request.displayName): \(request.summary)"
    }
}

struct DeckPreview: View {
    @ObservedObject var deck: AgentDeck

    var body: some View {
        switch deck.selectedRow {
        case .thread(let thread): ThreadPreviewPane(thread: thread, store: deck.store)
        case .start: StartPreviewPane(deck: deck)
        case .folder(let folder): FolderPreviewPane(folder: folder, store: deck.store)
        default: StartPreviewPane(deck: deck)
        }
    }
}

struct StartPreviewPane: View {
    @ObservedObject var deck: AgentDeck

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer()
            ClaudeMark(size: 30)
            Text(deck.prompt.isEmpty ? "What should Claude work on?" : "Ready when you are")
                .font(.system(size: 18, weight: .semibold))
            VStack(alignment: .leading, spacing: 8) {
                fact("folder", deck.folder.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "Choose a folder with ⌘O")
                fact("cpu", "\(deck.store.catalog.displayName(for: deck.options.model)) · \(deck.options.effort.title) reasoning")
                fact(deck.options.permissionMode.symbol, deck.options.permissionMode.explanation)
                if deck.options.ultracode { fact("point.3.connected.trianglepath.dotted", "Ultracode on") }
            }
            Divider().padding(.vertical, 4)
            Text("Search remembers the conversation, not just titles. Try a file name, “is:running”, “yesterday” or “in xcast”.")
                .font(.system(size: 11.5)).foregroundStyle(.tertiary)
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fact(_ symbol: String, _ text: String) -> some View {
        Label(text, systemImage: symbol).font(.system(size: 12.5)).foregroundStyle(.secondary)
    }
}

struct FolderPreviewPane: View {
    let folder: FolderSuggestion
    @ObservedObject var store: AgentStore

    var body: some View {
        let threads = store.threads.filter { $0.folder == folder.path }
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "folder.fill").font(.system(size: 30)).foregroundStyle(AgentTheme.claude)
            Text(folder.name).font(.system(size: 18, weight: .semibold))
            Text(folder.displayPath).font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
            Text(threads.isEmpty ? "No threads here yet" : "\(threads.count) thread\(threads.count == 1 ? "" : "s") here")
                .font(.system(size: 12.5)).foregroundStyle(.secondary)
            ForEach(threads.prefix(5)) { thread in
                Label(thread.title, systemImage: "bubble.left").font(.system(size: 12)).lineLimit(1)
            }
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ThreadPreviewPane: View {
    let thread: AgentThread
    @ObservedObject var store: AgentStore

    var body: some View {
        let attention = AttentionRanking.attention(of: thread, now: Date())
        let transcript = store.session(for: thread.id)?.transcript
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    StatusPill(attention: attention)
                    Text(thread.updatedAt.agentRelative).font(.system(size: 11)).foregroundStyle(.tertiary)
                }
                Text(thread.title).font(.system(size: 17, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                Text("\(thread.folderName) · \(store.catalog.displayName(for: thread.options.model)) \(thread.options.effort.title)")
                    .font(.system(size: 11.5)).foregroundStyle(.secondary)
                if let request = transcript?.pendingPermissions.first {
                    Label(request.isQuestion ? "Claude has a question for you" : "Wants to run \(request.displayName): \(request.summary)",
                          systemImage: "hand.raised.fill")
                        .font(.system(size: 12)).foregroundStyle(.orange)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Color.orange.opacity(0.1)))
                } else if thread.state == .running, let activity = transcript?.activityLine {
                    Label(activity, systemImage: "circle.dotted").font(.system(size: 12)).foregroundStyle(.green).lineLimit(2)
                }
                if let prompt = transcript?.userMessages.last {
                    Text(prompt)
                        .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(3)
                        .padding(.leading, 10)
                        .overlay(alignment: .leading) { Capsule().fill(AgentTheme.hairline).frame(width: 2) }
                }
                MarkdownText(text: String((transcript?.lastAssistantText ?? thread.lastMessage).suffix(1400)))
                if !thread.touchedFiles.isEmpty {
                    FlowFiles(paths: thread.touchedFiles)
                }
                HStack(spacing: 10) {
                    keyHint("↵", "Open")
                    keyHint("⌘D", thread.isDone ? "Reopen" : "Done")
                    keyHint("⌘P", thread.isPinned ? "Unpin" : "Pin")
                    keyHint("⌘⌫", "Archive")
                }
                .padding(.top, 4)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func keyHint(_ keys: String, _ label: String) -> some View {
        HStack(spacing: 4) { Keycap(text: keys); Text(label).font(.system(size: 11)).foregroundStyle(.secondary) }
    }
}

struct FlowFiles: View {
    let paths: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("CHANGED").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
            ForEach(paths.prefix(6), id: \.self) { path in
                Label(URL(fileURLWithPath: path).lastPathComponent, systemImage: "doc.text")
                    .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(.secondary)
            }
            if paths.count > 6 { Text("+\(paths.count - 6) more").font(.system(size: 11)).foregroundStyle(.tertiary) }
        }
    }
}
