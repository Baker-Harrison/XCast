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
    private lazy var windows = AgentWindowController(store: store)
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
        windows.close()
        started = false
    }

    public func commands() -> [ModuleCommand] {
        let keywords = ["agent", "claude", "code", "thread", "chat", "ai"]
        return [
            ModuleCommand(id: "new", title: "New Agent Thread", subtitle: "Choose a folder", symbol: "square.and.pencil", color: color,
                          keywords: keywords + ["new", "start", "folder"],
                          action: .search(title: "Choose Folder", placeholder: "Type a path like ~/Developer/… or a folder name",
                                          live: nil) { [weak self] query in self?.folderCommands(query) ?? [] }),
            ModuleCommand(id: "threads", title: "Agent Threads", subtitle: threadsSubtitle, symbol: "bubble.left.and.text.bubble.right",
                          color: color, keywords: keywords + ["inbox", "running", "review", "history", "search"],
                          action: .search(title: "Agent Threads", placeholder: "Search threads by what you remember…",
                                          live: ModuleLiveList(refreshInterval: 1, didAppear: {}, didDisappear: {})) { [weak self] query in
                              self?.threadCommands(query) ?? []
                          }),
            ModuleCommand(id: "window", title: "Open Agents Window", symbol: "macwindow", color: color, keywords: keywords,
                          action: .run { [weak self] in self?.windows.show(); return nil }),
        ]
    }

    private var threadsSubtitle: String {
        let groups = store.ordered()
        let needs = groups.first { $0.0 == .needsYou }?.1.count ?? 0
        let working = groups.first { $0.0 == .working }?.1.count ?? 0
        let parts = [needs > 0 ? "\(needs) need you" : nil, working > 0 ? "\(working) working" : nil].compactMap { $0 }
        return parts.isEmpty ? "Inbox" : parts.joined(separator: " · ")
    }

    public func launcherHighlights() -> [ModuleCommand] {
        guard store.preferences.showsInLauncherRoot else { return [] }
        let urgent = store.ordered().filter { $0.0 <= .working }.flatMap(\.1)
        return urgent.prefix(5).map { threadCommand($0, section: nil) }
    }

    public func results(for query: String) -> [ModuleCommand] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix(">") {
            let prompt = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
            guard !prompt.isEmpty else { return [] }
            return quickStartCommands(prompt)
        }
        guard trimmed.count >= 3 else { return [] }
        return store.search(trimmed).filter { !$0.isArchived }.prefix(4).map { threadCommand($0, section: nil) }
    }

    private func quickStartCommands(_ prompt: String) -> [ModuleCommand] {
        var list: [ModuleCommand] = []
        if let folder = store.folderSuggestions(for: "").first {
            list.append(ModuleCommand(
                id: "quick-start", title: "Start Agent: \(prompt)", subtitle: "in \(folder.displayPath)", symbol: "paperplane.fill",
                color: color, accessory: "Agents",
                action: .run { [weak self] in
                    guard let self else { return nil }
                    let thread = self.store.startThread(in: folder.path, prompt: prompt, options: self.store.preferences.options(for: folder.path))
                    self.windows.showThread(thread.id)
                    return nil
                },
                extraActions: [ModuleAction("Choose Folder…", symbol: "folder") { [weak self] in
                    self?.windows.showNewThread(draft: prompt)
                    return nil
                }]))
        } else {
            list.append(ModuleCommand(id: "quick-start", title: "Start Agent: \(prompt)", subtitle: "Choose a folder",
                                      symbol: "paperplane.fill", color: color, accessory: "Agents",
                                      action: .run { [weak self] in self?.windows.showNewThread(draft: prompt); return nil }))
        }
        return list
    }

    private func folderCommands(_ query: String) -> [ModuleCommand] {
        store.folderSuggestions(for: query).map { folder in
            ModuleCommand(
                id: "folder:\(folder.path)", title: folder.name, subtitle: folder.displayPath,
                symbol: folder.kind == .repository ? "arrow.triangle.branch" : (folder.kind == .recent ? "clock" : "folder"),
                color: .secondary, accessory: FolderPickerView.title(folder.kind).capitalized,
                action: .run { [weak self] in self?.windows.showNewThread(folder: folder.path); return nil },
                extraActions: [ModuleAction("Reveal in Finder", symbol: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: folder.path)])
                    return nil
                }],
                actionTitle: "Start Thread Here",
                completion: store.completion(for: query, suggestion: folder))
        }
    }

    private func threadCommands(_ query: String) -> [ModuleCommand] {
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            return store.ordered(includeArchived: false).flatMap { group, threads in
                threads.prefix(group == .done ? 15 : 50).map { threadCommand($0, section: group.title) }
            }
        }
        return store.search(query).prefix(40).map { threadCommand($0, section: nil) }
    }

    private func threadCommand(_ thread: AgentThread, section: String?) -> ModuleCommand {
        let attention = AttentionRanking.attention(of: thread, now: Date())
        let id = thread.id
        let store = self.store
        let activity = thread.state == .running ? store.session(for: id)?.transcript.activityLine : nil
        var extras = [
            ModuleAction(thread.isDone ? "Mark as Not Done" : "Mark as Done", symbol: "checkmark.circle", keepsLauncherOpen: true,
                         shortcut: ModuleShortcut("d", [.command, .shift])) {
                store.setDone(id, !thread.isDone)
                return thread.isDone ? "Moved back to active work" : "Marked as done"
            },
            ModuleAction(thread.isPinned ? "Unpin" : "Pin", symbol: "pin", keepsLauncherOpen: true,
                         shortcut: ModuleShortcut("p", [.command, .shift])) {
                store.togglePinned(id)
                return nil
            },
            ModuleAction("New Thread in \(thread.folderName)", symbol: "square.and.pencil", shortcut: .command("n")) { [weak self] in
                self?.windows.showNewThread(folder: thread.folder)
                return nil
            },
            ModuleAction("Reveal Folder", symbol: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: thread.folder)])
                return nil
            },
            ModuleAction(thread.isArchived ? "Unarchive" : "Archive", symbol: "archivebox", keepsLauncherOpen: true) {
                store.setArchived(id, !thread.isArchived)
                return thread.isArchived ? "Unarchived" : "Archived"
            },
        ]
        if thread.state == .running {
            extras.insert(ModuleAction("Stop", symbol: "stop.circle", keepsLauncherOpen: true, shortcut: .command(".")) {
                store.session(for: id)?.interrupt()
                return "Stopping…"
            }, at: 0)
        }
        return ModuleCommand(
            id: "thread:\(id)", title: thread.title,
            subtitle: [thread.folderName, activity ?? thread.lastMessage].filter { !$0.isEmpty }.joined(separator: " · "),
            symbol: attention.symbol, color: AgentTheme.color(for: attention),
            keywords: [thread.folderName], accessory: attention == .working ? "Working" : thread.updatedAt.agentRelative,
            action: .run { [weak self] in self?.windows.showThread(id); return nil },
            extraActions: extras, section: section, badge: attention <= .review ? attention.title : nil,
            actionTitle: "Open Thread",
            detailView: { AnyView(ThreadPreview(store: store, threadID: id)) })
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

    func showWindow() { windows.show() }
    func showNewThread() { windows.showNewThread() }
    func showThread(_ id: String) { windows.showThread(id) }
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
        menu.addItem(item("New Thread…", #selector(newThread)))
        menu.addItem(item("Open Agents Window", #selector(openWindow)))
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

    @objc private func newThread() { module?.showNewThread() }
    @objc private func openWindow() { module?.showWindow() }
    @objc private func openThread(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        module?.showThread(id)
    }
}
