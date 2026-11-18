import SwiftUI

struct AgentSidebar: View {
    @ObservedObject var workspace: AgentWorkspace
    @State private var expandedGroups: Set<Attention> = [.needsYou, .review, .working, .recent]
    @FocusState private var searchFocused: Bool

    private var store: AgentStore { workspace.store }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search threads", text: $workspace.sidebarQuery)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .onSubmit { if let first = store.search(workspace.sidebarQuery).first { workspace.select(first.id) } }
                    .onKeyPress(.escape) {
                        workspace.sidebarQuery = ""
                        workspace.composerFocus += 1
                        return .handled
                    }
                if !workspace.sidebarQuery.isEmpty {
                    Button { workspace.sidebarQuery = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.tertiary)
                }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(AgentTheme.subtle))
            .padding(.horizontal, 12)
            .padding(.top, 38)
            .padding(.bottom, 8)
            Button { workspace.beginNewThread() } label: {
                HStack {
                    Image(systemName: "square.and.pencil")
                    Text("New Thread")
                    Spacer()
                    Text("⌘N").foregroundStyle(.tertiary)
                }
                .font(.system(size: 13))
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8).fill(workspace.selection == .newThread ? AgentTheme.subtle : .clear))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2, pinnedViews: []) {
                    if workspace.sidebarQuery.trimmingCharacters(in: .whitespaces).isEmpty {
                        ForEach(store.ordered(includeArchived: true), id: \.0) { group, threads in
                            groupHeader(group, count: threads.count)
                            if expandedGroups.contains(group) {
                                ForEach(threads) { thread in row(thread) }
                            }
                        }
                    } else {
                        let results = store.search(workspace.sidebarQuery)
                        if results.isEmpty {
                            Text("No threads match. Try words from the conversation, a file name, “is:running” or “last week”.")
                                .font(.system(size: 12)).foregroundStyle(.secondary).padding(12)
                        }
                        ForEach(results) { thread in row(thread) }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
            }
            UsageFooter(rateLimit: store.rateLimit)
        }
        .onChange(of: workspace.sidebarFocus) { searchFocused = true }
    }

    private func groupHeader(_ group: Attention, count: Int) -> some View {
        Button {
            if expandedGroups.contains(group) { expandedGroups.remove(group) } else { expandedGroups.insert(group) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .rotationEffect(.degrees(expandedGroups.contains(group) ? 90 : 0))
                Text(group.title.uppercased()).font(.system(size: 10.5, weight: .semibold))
                Text("\(count)").font(.system(size: 10.5))
                Spacer()
            }
            .foregroundStyle(group == .needsYou ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.secondary))
            .padding(.horizontal, 8)
            .padding(.top, 12).padding(.bottom, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func row(_ thread: AgentThread) -> some View {
        let attention = AttentionRanking.attention(of: thread, now: Date())
        let isSelected = workspace.selectedThreadID == thread.id
        let activity = thread.state == .running ? (store.session(for: thread.id)?.transcript.activityLine ?? "Working…") : nil
        return Button { workspace.select(thread.id) } label: {
            HStack(alignment: .top, spacing: 9) {
                StatusDot(attention: attention, state: thread.state).padding(.top, 4)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        if thread.isPinned { Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(.secondary) }
                        Text(thread.title).font(.system(size: 13, weight: thread.hasUnseenResult ? .semibold : .regular)).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(thread.updatedAt.agentRelative).font(.system(size: 11)).foregroundStyle(.tertiary)
                    }
                    Text([thread.folderName, activity ?? thread.lastMessage].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(isSelected ? AgentTheme.accent.opacity(0.18) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { ThreadMenu(workspace: workspace, thread: thread) }
        .accessibilityLabel("\(thread.title), \(attention.title), \(thread.folderName)")
    }
}

struct StatusDot: View {
    let attention: Attention
    let state: AgentRunState

    var body: some View {
        Group {
            if state == .running {
                ProgressView().controlSize(.mini).frame(width: 9, height: 9).scaleEffect(0.7)
            } else {
                Circle()
                    .fill(attention == .done || attention == .archived || attention == .recent ? Color.secondary.opacity(0.35) : AgentTheme.color(for: attention))
                    .frame(width: 8, height: 8)
            }
        }
        .frame(width: 10, height: 10)
    }
}

struct ThreadMenu: View {
    @ObservedObject var workspace: AgentWorkspace
    let thread: AgentThread

    var body: some View {
        let store = workspace.store
        Button(thread.isPinned ? "Unpin" : "Pin") { store.togglePinned(thread.id) }
        Button(thread.isDone ? "Mark as Not Done" : "Mark as Done") { store.setDone(thread.id, !thread.isDone) }
        Button(thread.isArchived ? "Unarchive" : "Archive") { store.setArchived(thread.id, !thread.isArchived) }
        Button("Rename…") { workspace.renamingThreadID = thread.id }
        Divider()
        Button("Reveal Folder in Finder") { workspace.revealFolder(thread.folder) }
        Button("Copy Session ID") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(thread.sessionID, forType: .string)
        }
        Button("New Thread in \(thread.folderName)") { workspace.beginNewThread(folder: thread.folder) }
        Divider()
        Button("Delete", role: .destructive) {
            if workspace.selectedThreadID == thread.id { workspace.beginNewThread() }
            store.delete(thread.id)
        }
    }
}

struct UsageFooter: View {
    let rateLimit: RateLimitSnapshot?

    var body: some View {
        if let rateLimit, rateLimit.fiveHour != nil || rateLimit.sevenDay != nil {
            HStack(spacing: 12) {
                meter("5h", rateLimit.fiveHour)
                meter("7d", rateLimit.sevenDay)
                Spacer()
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .help("Your Claude plan's usage, as reported by Claude Code")
        }
    }

    @ViewBuilder
    private func meter(_ label: String, _ value: Double?) -> some View {
        if let value {
            HStack(spacing: 5) {
                Text(label)
                ProgressView(value: min(1, max(0, value))).frame(width: 46).tint(value > 0.8 ? .orange : AgentTheme.accent)
                Text("\(Int((value * 100).rounded()))%")
            }
        }
    }
}
