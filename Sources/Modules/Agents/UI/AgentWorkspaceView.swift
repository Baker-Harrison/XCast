import SwiftUI

struct AgentWorkspaceView: View {
    @ObservedObject var workspace: AgentWorkspace

    var body: some View {
        HStack(spacing: 0) {
            AgentSidebar(workspace: workspace)
                .frame(width: 290)
                .background(.thinMaterial)
            Divider()
            ZStack {
                Color(nsColor: .windowBackgroundColor)
                switch workspace.selection {
                case .newThread:
                    NewThreadView(workspace: workspace)
                case .thread(let id):
                    if let session = workspace.store.session(for: id), let thread = workspace.store.thread(id) {
                        ThreadDetailView(workspace: workspace, session: session, threadID: thread.id)
                            .id(id)
                    } else {
                        NewThreadView(workspace: workspace)
                    }
                }
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .sheet(item: Binding(get: { workspace.renamingThreadID.map(RenameTarget.init) },
                             set: { workspace.renamingThreadID = $0?.id })) { target in
            RenameSheet(title: workspace.store.thread(target.id)?.title ?? "") { newTitle in
                workspace.store.rename(target.id, to: newTitle)
                workspace.renamingThreadID = nil
            }
        }
    }
}

struct RenameTarget: Identifiable {
    let id: String
}

struct RenameSheet: View {
    @State var title: String
    let save: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    init(title: String, save: @escaping (String) -> Void) {
        _title = State(initialValue: title)
        self.save = save
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Rename Thread").font(.headline)
            TextField("Title", text: $title).textFieldStyle(.roundedBorder).frame(width: 340).onSubmit { save(title) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Rename") { save(title) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
    }
}

struct ThreadDetailView: View {
    @ObservedObject var workspace: AgentWorkspace
    @ObservedObject var session: AgentSession
    let threadID: String

    private var thread: AgentThread? { workspace.store.thread(threadID) }

    var body: some View {
        VStack(spacing: 0) {
            if let thread { header(thread) }
            Divider()
            TranscriptView(session: session)
            if let thread {
                ComposerView(draft: workspace.draftBinding(threadID), options: workspace.optionsBinding(for: threadID),
                             catalog: workspace.store.catalog, preferences: workspace.store.preferences,
                             isWorking: session.isTurnActive, focusRequest: workspace.composerFocus,
                             warning: warning(thread),
                             placeholder: session.isTurnActive ? "Queue a follow-up…" : "Reply… @ files, / commands",
                             onSend: { workspace.send(to: threadID) }, onStop: { session.interrupt() })
                    .frame(maxWidth: 820)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 18)
                    .padding(.top, 6)
            }
        }
    }

    private func warning(_ thread: AgentThread) -> String? {
        if session.ultracodeUnavailable { return "Ultracode isn't available for this session" }
        if session.fastModeUnavailableReason != nil, thread.options.speed == .fast { return "Fast mode isn't available right now" }
        return nil
    }

    private func header(_ thread: AgentThread) -> some View {
        let attention = AttentionRanking.attention(of: thread, now: Date())
        return HStack(spacing: 10) {
            StatusDot(attention: attention, state: thread.state)
            VStack(alignment: .leading, spacing: 2) {
                Text(thread.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    .onTapGesture(count: 2) { workspace.renamingThreadID = thread.id }
                Button { workspace.revealFolder(thread.folder) } label: {
                    Text((thread.folder as NSString).abbreviatingWithTildeInPath)
                        .font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Reveal in Finder")
            }
            Spacer()
            Text(attention.title)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(AgentTheme.color(for: attention).opacity(0.15)))
                .foregroundStyle(AgentTheme.color(for: attention))
            if session.isTurnActive {
                Button { session.interrupt() } label: { Label("Stop", systemImage: "stop.circle") }
                    .help("Stop (⌘.)")
            }
            Button { workspace.store.togglePinned(thread.id) } label: {
                Image(systemName: thread.isPinned ? "pin.fill" : "pin")
            }
            .help(thread.isPinned ? "Unpin (⇧⌘P)" : "Pin (⇧⌘P)")
            Button { workspace.store.setDone(thread.id, !thread.isDone) } label: {
                Label(thread.isDone ? "Reopen" : "Done", systemImage: thread.isDone ? "arrow.uturn.left.circle" : "checkmark.circle")
            }
            .help(thread.isDone ? "Move back to your active work (⇧⌘D)" : "Mark as done (⇧⌘D)")
            Menu {
                ThreadMenu(workspace: workspace, thread: thread)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 20)
        .padding(.top, 30)
        .padding(.bottom, 10)
    }
}

struct TranscriptView: View {
    @ObservedObject var session: AgentSession

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(session.transcript.entries) { entry in
                        row(entry).id(entry.id)
                    }
                    if session.isTurnActive {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(session.transcript.activityLine ?? "Thinking…")
                                .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                        .id("activity")
                    }
                    Color.clear.frame(height: 8).id("bottom")
                }
                .frame(maxWidth: 780)
                .padding(.horizontal, 28)
                .padding(.top, 18)
                .frame(maxWidth: .infinity)
            }
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
            .onChange(of: scrollSignature) { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }

    private var scrollSignature: String {
        let last = session.transcript.entries.last
        var length = 0
        if case .assistant(let text, _, _) = last?.kind { length = text.count }
        return "\(session.transcript.entries.count)-\(length)-\(session.isTurnActive)"
    }

    @ViewBuilder
    private func row(_ entry: TranscriptEntry) -> some View {
        switch entry.kind {
        case .user(let text): UserMessageRow(text: text)
        case .assistant(let text, _, let streaming): AssistantMessageRow(text: text, isStreaming: streaming)
        case .tool(let tool): ToolCallRow(tool: tool)
        case .permission(let request, let resolution):
            PermissionCard(request: request, resolution: resolution) { session.answer(request, with: $0) }
        case .notice(let text, let isError): NoticeRow(text: text, isError: isError)
        case .finished(let outcome): TurnFooterRow(outcome: outcome)
        }
    }
}
