import AppKit
import SwiftUI
import XCastKit

@MainActor
public final class AgentsModule: XCastModule {
    public let id = "agents"
    public let name = "Agents"
    public let summary = "Start and manage Claude Code threads in any folder, with a chat window and a smart inbox."
    public let symbol = "sparkles"
    public let color = Color(red: 0.85, green: 0.47, blue: 0.34)

    private lazy var store = AgentStore()
    private lazy var surface = AgentSurface(store: store)
    private var started = false

    public init() {}

    public func start() {
        started = true
        Task { [store] in await store.resumeLiveThreads() }
        store.refreshAvailability()
        store.refreshRepositories()
        if let folder = store.folderSuggestions(for: "").first?.path { store.refreshCommands(for: folder) }
    }

    public func stop() {
        guard started else { return }
        store.shutdown()
        started = false
    }

    public func releaseMemory() {
        guard started else { return }
        store.releaseMemory()
    }

    public func commands() -> [ModuleCommand] {
        let keywords = ["agent", "claude", "code", "thread", "chat", "ai"]
        return [
            ModuleCommand(id: "new", title: "New Agent Thread", subtitle: "Ask Claude Code to work in a folder",
                          symbol: "plus.bubble", color: color, keywords: keywords + ["new", "start", "ask"],
                          action: .runInLauncher { [weak self] in self?.surface.present(); return nil }),
            ModuleCommand(id: "threads", title: "All Agent Threads", subtitle: threadsSubtitle, symbol: "tray.full",
                          color: color, keywords: keywords + ["inbox", "history", "done", "archive"],
                          action: .liveList(title: "Agent Threads", placeholder: "Search threads…",
                                            live: ModuleLiveList(refreshInterval: 2, didAppear: {}, didDisappear: {})) { [weak self] in
                              guard let self else { return [] }
                              return self.store.ordered(includeArchived: true).flatMap { group, threads in
                                  threads.map { self.threadCommand($0, section: group.title) }
                              }
                          }),
        ]
    }

    private var threadsSubtitle: String {
        let count = store.threads.filter { !$0.isArchived }.count
        return count == 0 ? "No threads yet" : "\(count) thread\(count == 1 ? "" : "s")"
    }

    public func launcherHighlights() -> [ModuleCommand] {
        guard store.preferences.showsInLauncherRoot else { return [] }
        let active = store.ordered().filter { $0.0 <= .recent }.flatMap(\.1)
        var rows = active.prefix(5).map { threadCommand($0, section: nil) }
        rows.append(ModuleCommand(id: "new-thread", title: "New thread", subtitle: active.isEmpty ? "Ask Claude Code to work in a folder" : nil,
                                  symbol: "plus", color: .secondary, accessory: "Claude Code",
                                  action: .runInLauncher { [weak self] in self?.surface.present(); return nil }))
        return rows
    }

    public func results(for query: String) -> [ModuleCommand] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix(">") {
            let prompt = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
            return prompt.isEmpty ? [] : [askCommand(prompt)]
        }
        guard trimmed.count >= 3 else { return [] }
        return store.search(trimmed).filter { !$0.isArchived }.prefix(3).map { threadCommand($0, section: nil) }
    }

    public func fallbackResults(for query: String) -> [ModuleCommand] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.hasPrefix(">") else { return [] }
        return [askCommand(trimmed)]
    }

    private func askCommand(_ prompt: String) -> ModuleCommand {
        ModuleCommand(id: "ask", title: "Ask Claude Code", subtitle: "“\(prompt)”", symbol: "arrow.up.circle.fill", color: color,
                      accessory: "Agents",
                      action: .runInLauncher { [weak self] in self?.surface.present(prompt: prompt); return nil })
    }

    private func threadCommand(_ thread: AgentThread, section: String?) -> ModuleCommand {
        let attention = AttentionRanking.attention(of: thread, now: Date())
        let id = thread.id
        let store = self.store
        let session = thread.state == .running || thread.state == .waitingForYou ? store.session(for: id) : nil
        let detail = session?.transcript.pendingPermissions.first.map { $0.isQuestion ? "Has a question for you" : "Wants to run \($0.displayName): \($0.summary)" }
            ?? session?.transcript.activityLine ?? thread.lastMessage.replacingOccurrences(of: "\n", with: " ")
        return ModuleCommand(
            id: "thread:\(id)", title: thread.title,
            subtitle: [thread.folderName, detail].filter { !$0.isEmpty }.joined(separator: " · "),
            symbol: attention.symbol, color: AgentTheme.color(for: attention), keywords: [thread.folderName],
            accessory: attention <= .working ? attention.title : thread.updatedAt.agentRelative,
            action: .runInLauncher { [weak self] in self?.surface.present(thread: id); return nil },
            extraActions: [
                ModuleAction(thread.isDone ? "Mark as Not Done" : "Mark as Done", symbol: "checkmark.circle", keepsLauncherOpen: true,
                             shortcut: .command("d")) {
                    store.setDone(id, !thread.isDone)
                    return thread.isDone ? "Moved back to active work" : "Marked as done"
                },
                ModuleAction(thread.isPinned ? "Unpin" : "Pin to Top", symbol: "pin", keepsLauncherOpen: true,
                             shortcut: ModuleShortcut("p", [.command, .shift])) {
                    store.togglePinned(id)
                    return nil
                },
                ModuleAction(thread.isArchived ? "Unarchive" : "Archive", symbol: "archivebox", keepsLauncherOpen: true) {
                    store.setArchived(id, !thread.isArchived)
                    return thread.isArchived ? "Unarchived" : "Archived"
                },
            ],
            section: section, actionTitle: "Open Thread")
    }

    public func menuItems() -> [NSMenuItem] {
        let item = NSMenuItem(title: name, action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        let menu = NSMenu()
        menu.delegate = menuFiller
        item.submenu = menu
        return [item]
    }

    private lazy var menuFiller = AgentsMenuFiller(module: self)

    func showDeck() { surface.present() }
    func showThread(_ id: String) { surface.present(thread: id) }
    var currentStore: AgentStore { store }

    public func settingsView() -> AnyView? {
        AnyView(AgentsSettingsView(store: store, preferences: store.preferences))
    }
}

@MainActor
final class AgentsMenuFiller: NSObject, NSMenuDelegate {
    weak var module: AgentsModule?

    init(module: AgentsModule) { self.module = module }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let module else { return }
        menu.addItem(item("New Thread…", #selector(openDeck)))
        let urgent = module.currentStore.ordered().filter { $0.0 <= .working }
        for (group, threads) in urgent {
            menu.addItem(.separator())
            let header = NSMenuItem(title: group.title, action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for thread in threads.prefix(6) {
                let entry = item(thread.title, #selector(openThread(_:)))
                entry.representedObject = thread.id
                menu.addItem(entry)
            }
        }
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func openDeck() { module?.showDeck() }
    @objc private func openThread(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        module?.showThread(id)
    }
}
