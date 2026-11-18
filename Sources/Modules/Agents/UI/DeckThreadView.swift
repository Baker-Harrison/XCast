import SwiftUI

struct DeckThreadView: View {
    @ObservedObject var deck: AgentDeck
    @ObservedObject var session: AgentSession
    let threadID: String
    @State private var isPickerOpen = false

    var body: some View {
        VStack(spacing: 0) {
            if let thread = deck.store.thread(threadID) { header(thread) }
            Divider().opacity(0.6)
            TranscriptView(session: session)
            if let thread = deck.store.thread(threadID) {
                ComposerView(draft: deck.replyBinding(threadID), options: deck.optionsBinding(for: threadID),
                             catalog: deck.store.catalog, preferences: deck.store.preferences,
                             isWorking: session.isTurnActive, focusRequest: deck.focusRequest,
                             warning: warning(thread),
                             placeholder: session.isTurnActive ? "Add a follow-up — Claude reads it next" : "Reply… @ files, / commands",
                             onSend: { deck.sendReply(to: threadID) }, onStop: { session.interrupt() })
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)
                    .padding(.top, 4)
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
            Button { deck.goHome() } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
                    Text("Agents")
                }
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Capsule().fill(AgentTheme.subtle))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Back to all threads (esc)")
            StatusGlyph(attention: attention, state: thread.state)
            VStack(alignment: .leading, spacing: 1) {
                Text(thread.title).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                Text((thread.folder as NSString).abbreviatingWithTildeInPath)
                    .font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.head)
            }
            Spacer(minLength: 8)
            StatusPill(attention: attention)
            if session.isTurnActive {
                iconButton("stop.fill", help: "Stop (⌘.)") { session.interrupt() }
            }
            iconButton(thread.isPinned ? "pin.fill" : "pin", help: thread.isPinned ? "Unpin (⌘P)" : "Pin (⌘P)") {
                deck.store.togglePinned(threadID)
            }
            Button { deck.store.setDone(threadID, !thread.isDone) } label: {
                Label(thread.isDone ? "Reopen" : "Done", systemImage: thread.isDone ? "arrow.uturn.left" : "checkmark")
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(thread.isDone ? AgentTheme.subtle : Color.green.opacity(0.18)))
                    .foregroundStyle(thread.isDone ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.green))
            }
            .buttonStyle(.plain)
            .help(thread.isDone ? "Move back to active work (⌘D)" : "Mark as done (⌘D)")
            Menu {
                Button("Reveal Folder in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: thread.folder)]) }
                Button("Copy Session ID") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(thread.sessionID, forType: .string)
                }
                Button(thread.isArchived ? "Unarchive" : "Archive") { deck.store.setArchived(threadID, !thread.isArchived) }
                Divider()
                Button("Delete Thread", role: .destructive) {
                    deck.goHome()
                    deck.store.delete(threadID)
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                .frame(width: 26, height: 26)
                .background(Circle().fill(AgentTheme.subtle))
        }
        .buttonStyle(.plain)
        .help(help)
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
                            SpinningMark(size: 13, isSpinning: true)
                            Text(session.transcript.activityLine ?? "Thinking…")
                                .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                    }
                    Color.clear.frame(height: 6).id("bottom")
                }
                .frame(maxWidth: 760)
                .padding(.horizontal, 22)
                .padding(.top, 16)
                .frame(maxWidth: .infinity)
            }
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
            .onChange(of: scrollSignature) { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }

    private var scrollSignature: String {
        var length = 0
        if case .assistant(let text, _, _) = session.transcript.entries.last?.kind { length = text.count }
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
