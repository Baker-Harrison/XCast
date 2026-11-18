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
    private lazy var deck = AgentDeck(store: store)
    private var started = false

    public init() {}

    public func start() {
        started = true
        store.refreshAvailability()
        store.refreshRepositories()
    }

    public func stop() {
        guard started else { return }
        store.shutdown()
        started = false
    }

    public func commands() -> [ModuleCommand] {
        let keywords = ["agent", "claude", "code", "thread", "chat", "ai", "inbox"]
        return [
            ModuleCommand(id: "deck", title: "Agents", subtitle: deckSubtitle, symbol: "sparkles", color: color,
                          keywords: keywords + ["running", "review", "history", "search"],
                          action: .runInLauncher { [weak self] in self?.deck.present(); return nil }),
            ModuleCommand(id: "new", title: "New Agent Thread", subtitle: "Ask Claude Code to work in a folder",
                          symbol: "square.and.pencil", color: color, keywords: keywords + ["new", "start", "folder"],
                          action: .runInLauncher { [weak self] in self?.deck.present(prompt: ""); return nil }),
        ]
    }

    private var deckSubtitle: String {
        let groups = store.ordered()
        let needs = groups.first { $0.0 == .needsYou }?.1.count ?? 0
        let working = groups.first { $0.0 == .working }?.1.count ?? 0
        let review = groups.first { $0.0 == .review }?.1.count ?? 0
        let parts = [needs > 0 ? "\(needs) need you" : nil, review > 0 ? "\(review) to review" : nil,
                     working > 0 ? "\(working) working" : nil].compactMap { $0 }
        return parts.isEmpty ? "Your Claude Code threads" : parts.joined(separator: " · ")
    }

    public func launcherHighlights() -> [ModuleCommand] {
        guard store.preferences.showsInLauncherRoot else { return [] }
        let urgent = store.ordered().filter { $0.0 <= .working }.flatMap(\.1)
        return urgent.prefix(4).map(threadCommand)
    }

    public func results(for query: String) -> [ModuleCommand] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix(">") {
            let prompt = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
            guard !prompt.isEmpty else { return [] }
            return [ModuleCommand(id: "ask", title: "Ask Claude: \(prompt)", subtitle: "Opens Agents with this prompt",
                                  symbol: "arrow.up.circle.fill", color: color, accessory: "Agents",
                                  action: .runInLauncher { [weak self] in self?.deck.present(prompt: prompt); return nil })]
        }
        guard trimmed.count >= 3 else { return [] }
        return store.search(trimmed).filter { !$0.isArchived }.prefix(3).map(threadCommand)
    }

    private func threadCommand(_ thread: AgentThread) -> ModuleCommand {
        let attention = AttentionRanking.attention(of: thread, now: Date())
        let id = thread.id
        let store = self.store
        let activity = thread.state == .running ? store.session(for: id)?.transcript.activityLine : nil
        return ModuleCommand(
            id: "thread:\(id)", title: thread.title,
            subtitle: [thread.folderName, activity ?? thread.lastMessage].filter { !$0.isEmpty }.joined(separator: " · "),
            symbol: attention.symbol, color: AgentTheme.color(for: attention), keywords: [thread.folderName],
            accessory: attention.title,
            action: .runInLauncher { [weak self] in self?.deck.present(thread: id); return nil },
            extraActions: [
                ModuleAction(thread.isDone ? "Mark as Not Done" : "Mark as Done", symbol: "checkmark.circle", keepsLauncherOpen: true,
                             shortcut: .command("d")) {
                    store.setDone(id, !thread.isDone)
                    return thread.isDone ? "Moved back to active work" : "Marked as done"
                },
            ],
            actionTitle: "Open Thread")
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

    func showDeck() { deck.present() }
    func showThread(_ id: String) { deck.present(thread: id) }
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
        menu.addItem(item("Open Agents…", #selector(openDeck)))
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
