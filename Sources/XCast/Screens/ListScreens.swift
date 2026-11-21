import AppKit
import XCastKit
import SwiftUI
import XCastCore

final class ClipboardScreen: LauncherScreen {
    let title = "Clipboard History"
    let searchPlaceholder = "Search clipboard history…"
    let showsDetailPane = true
    var onUpdate: (() -> Void)?
    fileprivate let environment: AppEnvironment

    fileprivate static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    func sections(for query: String) -> [ResultSection] {
        let clipboard = environment.clipboard
        let entries = clipboard.history.search(query)
        if entries.isEmpty {
            let message = environment.settings.clipboardHistoryEnabled
                ? (query.isEmpty ? "Copy something to get started" : "No matching entries")
                : "Clipboard history is turned off in Settings"
            return [ResultSection(id: "empty", title: nil, items: [
                ResultItem(id: "clipboard-empty", title: message, icon: .symbol("doc.on.clipboard", .gray), actions: [])
            ])]
        }

        let pinned = entries.filter(\.isPinned)
        let recent = entries.filter { !$0.isPinned }
        return [
            ResultSection(id: "pinned", title: "Pinned", items: pinned.map(item)),
            ResultSection(id: "recent", title: query.isEmpty ? "Recent" : "Results", items: recent.map(item))
        ]
    }

    private func item(_ entry: ClipboardEntry) -> ResultItem {
        let clipboard = environment.clipboard
        if entry.isImage { return imageItem(entry) }
        let isURL = URLDetector.url(from: entry.text) != nil
        let icon: ItemIcon = isURL ? .symbol("link", .blue) : .symbol("text.alignleft", .orange)
        var metadata: [(label: String, value: String)] = []
        if let source = entry.sourceApp { metadata.append((label: "Application", value: source)) }
        metadata.append((label: "Copied", value: ClipboardScreen.relativeFormatter.localizedString(for: entry.date, relativeTo: Date())))
        metadata.append((label: "Characters", value: "\(entry.text.count)"))
        metadata.append((label: "Lines", value: "\(max(1, entry.lineCount))"))

        var actions = [
            CommonActions.paste(entry.text),
            ItemAction("Copy to Clipboard", symbol: "doc.on.doc") { vm in vm.copy(entry.text) },
            ItemAction(entry.isPinned ? "Unpin Entry" : "Pin Entry", symbol: entry.isPinned ? "pin.slash" : "pin",
                       shortcut: .commandShift("p")) { vm in
                clipboard.togglePin(entry.id)
                vm.refresh()
            },
            ItemAction("Delete Entry", symbol: "trash", shortcut: .control("x"), isDestructive: true) { vm in
                clipboard.remove(entry.id)
                vm.refresh()
            },
            ItemAction("Delete All Unpinned", symbol: "trash.fill", shortcut: .controlShift("x"), isDestructive: true) { vm in
                vm.push(ConfirmScreen(title: "Clear History", message: "Delete all unpinned clipboard entries?",
                                      confirmTitle: "Delete All", icon: .symbol("trash.fill", .red)) { vm in
                    clipboard.clear()
                    vm.pop()
                })
            }
        ]
        if let url = URLDetector.url(from: entry.text) {
            actions.insert(CommonActions.open(url, title: "Open in Browser"), at: 2)
        }
        return ResultItem(id: "clip:\(entry.id)", title: entry.title,
                          subtitle: nil,
                          icon: entry.isPinned ? .symbol("pin.fill", .orange) : icon,
                          accessory: ClipboardScreen.relativeFormatter.localizedString(for: entry.date, relativeTo: Date()),
                          detail: ItemDetail(text: entry.text, isMonospaced: false, metadata: metadata),
                          actions: actions)
    }
}

extension ClipboardScreen {
    fileprivate func imageItem(_ entry: ClipboardEntry) -> ResultItem {
        let clipboard = environment.clipboard
        let path = clipboard.imageURL(for: entry)?.path
        var metadata: [(label: String, value: String)] = []
        if let source = entry.sourceApp { metadata.append((label: "Application", value: source)) }
        metadata.append((label: "Copied", value: ClipboardScreen.relativeFormatter.localizedString(for: entry.date, relativeTo: Date())))
        var actions: [ItemAction] = []
        if let image = clipboard.image(for: entry) {
            actions.append(ItemAction("Paste to Active App", symbol: "doc.on.clipboard") { vm in vm.paste(image) })
            actions.append(ItemAction("Copy to Clipboard", symbol: "doc.on.doc") { vm in vm.copy(image) })
        }
        if let path { actions.append(CommonActions.revealInFinder(path)) }
        actions.append(ItemAction(entry.isPinned ? "Unpin Entry" : "Pin Entry", symbol: entry.isPinned ? "pin.slash" : "pin",
                                  shortcut: .commandShift("p")) { vm in
            clipboard.togglePin(entry.id)
            vm.refresh()
        })
        actions.append(ItemAction("Delete Entry", symbol: "trash", shortcut: .control("x"), isDestructive: true) { vm in
            clipboard.remove(entry.id)
            vm.refresh()
        })
        return ResultItem(id: "clip:\(entry.id)", title: entry.title, subtitle: nil,
                          icon: path.map { .preview($0) } ?? .symbol("photo", .purple),
                          accessory: ClipboardScreen.relativeFormatter.localizedString(for: entry.date, relativeTo: Date()),
                          detail: ItemDetail(text: entry.text, metadata: metadata, previewPath: path),
                          actions: actions)
    }
}

final class SnippetsScreen: LauncherScreen {
    let title = "Snippets"
    let searchPlaceholder = "Search snippets…"
    let showsDetailPane = true
    var onUpdate: (() -> Void)?
    private let environment: AppEnvironment

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    func sections(for query: String) -> [ResultSection] {
        let env = environment
        let q = query.trimmingCharacters(in: .whitespaces)
        var scoredSnippets: [(snippet: Snippet, score: Double)] = []
        for snippet in env.snippets.snippets {
            if q.isEmpty {
                scoredSnippets.append((snippet: snippet, score: 0))
            } else if let score = FuzzyMatcher.bestScore(q, candidates: [snippet.name, snippet.keyword, snippet.text]) {
                scoredSnippets.append((snippet: snippet, score: score))
            }
        }
        if !q.isEmpty { scoredSnippets.sort { $0.score > $1.score } }
        let snippets: [Snippet] = scoredSnippets.map { $0.snippet }

        let items = snippets.map { snippet -> ResultItem in
            let context = PlaceholderContext(clipboard: NSPasteboard.general.string(forType: .string))
            let expanded = PlaceholderExpander.expand(snippet.text, context: context)
            var metadata: [(label: String, value: String)] = [(label: "Name", value: snippet.name)]
            if !snippet.keyword.isEmpty { metadata.append((label: "Keyword", value: snippet.keyword)) }
            return ResultItem(
                id: "snippet:\(snippet.id)", title: snippet.name,
                subtitle: snippet.text.replacingOccurrences(of: "\n", with: " "),
                icon: .symbol("text.quote", .purple),
                accessory: snippet.keyword.isEmpty ? nil : snippet.keyword,
                detail: ItemDetail(text: expanded.text, metadata: metadata),
                actions: [
                    ItemAction("Paste Snippet", symbol: "doc.on.clipboard") { vm in
                        vm.paste(expanded.text, cursorOffsetFromEnd: expanded.cursorOffsetFromEnd)
                    },
                    ItemAction("Copy Snippet", symbol: "doc.on.doc") { vm in vm.copy(expanded.text) },
                    ItemAction("Edit Snippet", symbol: "pencil", shortcut: .command("e")) { vm in
                        vm.openSettings(.snippets, selecting: snippet.id)
                    },
                    ItemAction("Delete Snippet", symbol: "trash", shortcut: .control("x"), isDestructive: true) { vm in
                        env.snippets.delete(id: snippet.id)
                        vm.refresh()
                    }
                ])
        }

        let create = ResultItem(id: "snippet:create", title: "Create Snippet", icon: .symbol("plus", .purple),
                                actions: [ItemAction("Create Snippet", symbol: "plus") { vm in
                                    let created = env.snippets.add()
                                    vm.openSettings(.snippets, selecting: created.id)
                                }])
        return [
            ResultSection(id: "snippets", title: nil, items: items),
            ResultSection(id: "manage", title: nil, items: q.isEmpty || items.isEmpty ? [create] : [])
        ]
    }
}

final class QuickLinksScreen: LauncherScreen {
    let title = "Quick Links"
    let searchPlaceholder = "Search quick links…"
    var onUpdate: (() -> Void)?
    private let environment: AppEnvironment

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    static func item(for link: QuickLink, idPrefix: String) -> ResultItem {
        var actions: [ItemAction] = []
        if link.needsQuery {
            actions.append(ItemAction("Open Quick Link", symbol: "arrow.right") { vm in
                vm.push(ArgumentScreen(title: link.name, placeholder: "Query", icon: .symbol("link", .teal),
                                       actionTitle: "Open with") { value, vm in
                    if let url = link.url(for: value) { vm.open(url) }
                })
            })
        } else if let url = link.url() {
            actions.append(CommonActions.open(url, title: "Open Quick Link"))
            actions.append(CommonActions.copy(url.absoluteString, title: "Copy URL"))
        }
        actions.append(ItemAction("Edit Quick Link", symbol: "pencil", shortcut: .command("e")) { vm in
            vm.openSettings(.quickLinks, selecting: link.id)
        })
        return ResultItem(id: "\(idPrefix):\(link.id)", title: link.name,
                          subtitle: link.urlTemplate, icon: .symbol("link", .teal),
                          accessory: link.keyword.isEmpty ? "Quick Link" : link.keyword,
                          keywords: [link.keyword], actions: actions)
    }

    func sections(for query: String) -> [ResultSection] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let links = environment.quickLinks.links.filter {
            q.isEmpty || FuzzyMatcher.bestScore(q, candidates: [$0.name, $0.keyword, $0.urlTemplate]) != nil
        }
        return [ResultSection(id: "links", title: nil, items: links.map { QuickLinksScreen.item(for: $0, idPrefix: "ql") })]
    }
}

final class EmojiScreen: LauncherScreen {
    let title = "Emoji & Symbols"
    let searchPlaceholder = "Search emoji…"
    var onUpdate: (() -> Void)?

    func sections(for query: String) -> [ResultSection] {
        let results = EmojiCatalog.search(query, limit: 250)
        let items = results.map { emoji in
            ResultItem(id: "emoji:\(emoji.character)", title: emoji.name, icon: .text(emoji.character),
                       actions: [
                        ItemAction("Paste Emoji", symbol: "doc.on.clipboard") { vm in vm.paste(emoji.character) },
                        ItemAction("Copy Emoji", symbol: "doc.on.doc") { vm in vm.copy(emoji.character, message: "Copied \(emoji.character)") },
                        CommonActions.copy(emoji.name, title: "Copy Name", shortcut: .commandShift("n"))
                       ])
        }
        return [ResultSection(id: "emoji", title: query.isEmpty ? "All Emoji" : "Results", items: items)]
    }
}

final class FileSearchScreen: LauncherScreen {
    let title = "Search Files"
    let searchPlaceholder = "Search files by name…"
    var onUpdate: (() -> Void)?
    private(set) var isLoading = false

    private let environment: AppEnvironment
    private var metadataQuery: NSMetadataQuery?
    private var currentText = ""
    private var results: [String] = []
    private var debounce: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    func didDisappear() {
        debounce?.cancel()
        stopQuery()
    }

    func sections(for query: String) -> [ResultSection] {
        let text = query.trimmingCharacters(in: .whitespaces)
        if text != currentText {
            currentText = text
            scheduleSearch(text)
        }
        guard !text.isEmpty else {
            return [ResultSection(id: "hint", title: nil, items: [
                ResultItem(id: "files-hint", title: "Type to search files", icon: .symbol("doc.text.magnifyingglass", .blue), actions: [])
            ])]
        }
        let items = results.map { path -> ResultItem in
            let url = URL(fileURLWithPath: path)
            return ResultItem(id: "file:\(path)", title: url.lastPathComponent,
                              subtitle: (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath,
                              icon: .file(path),
                              actions: [CommonActions.open(url), CommonActions.revealInFinder(path),
                                        CommonActions.quickLook(path), CommonActions.openWith(path),
                                        CommonActions.copyPath(path)])
        }
        return [ResultSection(id: "files", title: isLoading && items.isEmpty ? "Searching…" : "Files", items: items)]
    }

    private func scheduleSearch(_ text: String) {
        debounce?.cancel()
        stopQuery()
        results = []
        guard !text.isEmpty else { isLoading = false; return }
        isLoading = true
        debounce = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            self?.startQuery(text)
        }
    }

    private func startQuery(_ text: String) {
        let query = NSMetadataQuery()
        query.predicate = NSPredicate(format: "%K LIKE[cd] %@", NSMetadataItemFSNameKey, "*\(text)*")
        query.searchScopes = environment.settings.fileSearchInHomeOnly
            ? [NSMetadataQueryUserHomeScope]
            : [NSMetadataQueryLocalComputerScope]
        query.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemFSContentChangeDateKey, ascending: false)]

        let names: [Notification.Name] = [.NSMetadataQueryDidFinishGathering, .NSMetadataQueryGatheringProgress, .NSMetadataQueryDidUpdate]
        observers = names.map { name in
            MainThread.observe(name, object: query) { [weak self] in self?.collect() }
        }
        metadataQuery = query
        query.start()
    }

    private func collect() {
        guard let query = metadataQuery else { return }
        query.disableUpdates()
        var paths: [String] = []
        let count = min(query.resultCount, 60)
        for index in 0..<count {
            if let item = query.result(at: index) as? NSMetadataItem,
            let path = item.value(forAttribute: NSMetadataItemPathKey) as? String {
                paths.append(path)
            }
        }
        query.enableUpdates()
        results = paths
        if !query.isGathering { isLoading = false }
        onUpdate?()
    }

    private func stopQuery() {
        metadataQuery?.stop()
        metadataQuery = nil
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
    }
}
