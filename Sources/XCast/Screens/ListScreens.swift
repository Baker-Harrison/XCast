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

        let now = Date()
        return [
            ResultSection(id: "pinned", title: "Pinned", items: entries.filter(\.isPinned).map { item($0, now: now) }),
            ResultSection(id: "recent", title: query.isEmpty ? "Recent" : "Results", items: entries.filter { !$0.isPinned }.map { item($0, now: now) })
        ]
    }

    private func baseMetadata(_ entry: ClipboardEntry, copiedAgo: String) -> [(label: String, value: String)] {
        (entry.sourceApp.map { [("Application", $0)] } ?? []) + [("Copied", copiedAgo)]
    }

    private func manageActions(_ entry: ClipboardEntry, includeClear: Bool = false) -> [ItemAction] {
        let clipboard = environment.clipboard
        var out = [
            ItemAction(entry.isPinned ? "Unpin Entry" : "Pin Entry", symbol: entry.isPinned ? "pin.slash" : "pin", shortcut: .commandShift("p")) {
                clipboard.togglePin(entry.id); $0.refresh()
            },
            ItemAction("Delete Entry", symbol: "trash", shortcut: .control("x"), isDestructive: true) {
                clipboard.remove(entry.id); $0.refresh()
            }
        ]
        if includeClear {
            out.append(ItemAction("Delete All Unpinned", symbol: "trash.fill", shortcut: .controlShift("x"), isDestructive: true) {
                $0.push(ConfirmScreen(title: "Clear History", message: "Delete all unpinned clipboard entries?",
                                      confirmTitle: "Delete All", icon: .symbol("trash.fill", .red)) { clipboard.clear(); $0.pop() })
            })
        }
        return out
    }

    private func item(_ entry: ClipboardEntry, now: Date) -> ResultItem {
        let copiedAgo = ClipboardScreen.relativeFormatter.localizedString(for: entry.date, relativeTo: now)
        if entry.isImage { return imageItem(entry, copiedAgo: copiedAgo) }
        let url = URLDetector.url(from: entry.text)
        let metadata = baseMetadata(entry, copiedAgo: copiedAgo)
            + [("Characters", "\(entry.text.count)"), ("Lines", "\(max(1, entry.lineCount))")]
        var actions = [CommonActions.paste(entry.text), ItemAction("Copy to Clipboard", symbol: "doc.on.doc") { $0.copy(entry.text) }]
        if let url { actions.append(CommonActions.open(url, title: "Open in Browser")) }
        actions += manageActions(entry, includeClear: true)
        return ResultItem(id: "clip:\(entry.id)", title: entry.title, subtitle: nil,
                          icon: entry.isPinned ? .symbol("pin.fill", .orange) : (url != nil ? .symbol("link", .blue) : .symbol("text.alignleft", .orange)),
                          accessory: copiedAgo, detail: ItemDetail(text: entry.text, isMonospaced: false, metadata: metadata), actions: actions)
    }

    private func imageItem(_ entry: ClipboardEntry, copiedAgo: String) -> ResultItem {
        let clipboard = environment.clipboard
        let path = clipboard.imageURL(for: entry)?.path
        var actions: [ItemAction] = []
        if let path {
            actions += [
                ItemAction("Paste to Active App", symbol: "doc.on.clipboard") { if let img = clipboard.image(for: entry) { $0.paste(img) } },
                ItemAction("Copy to Clipboard", symbol: "doc.on.doc") { if let img = clipboard.image(for: entry) { $0.copy(img) } },
                CommonActions.revealInFinder(path)
            ]
        }
        actions += manageActions(entry)
        return ResultItem(id: "clip:\(entry.id)", title: entry.title, subtitle: nil,
                          icon: path.map { .preview($0) } ?? .symbol("photo", .purple), accessory: copiedAgo,
                          detail: ItemDetail(text: entry.text, metadata: baseMetadata(entry, copiedAgo: copiedAgo), previewPath: path), actions: actions)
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
        let env = environment, q = query.trimmingCharacters(in: .whitespaces), fq = FuzzyMatcher.Query(q)
        let snippets = q.isEmpty ? env.snippets.snippets : env.snippets.snippets
            .compactMap { s in FuzzyMatcher.bestScore(fq, candidates: [s.name, s.keyword, s.text]).map { (s, $0) } }
            .sorted { $0.1 > $1.1 }.map(\.0)
        let context = PlaceholderContext(clipboard: NSPasteboard.general.string(forType: .string))

        let items = snippets.map { snippet -> ResultItem in
            let expanded = PlaceholderExpander.expand(snippet.text, context: context)
            let metadata = [("Name", snippet.name)] + (snippet.keyword.isEmpty ? [] : [("Keyword", snippet.keyword)])
            return ResultItem(
                id: "snippet:\(snippet.id)", title: snippet.name,
                subtitle: snippet.text.replacingOccurrences(of: "\n", with: " "),
                icon: .symbol("text.quote", .purple), accessory: snippet.keyword.isEmpty ? nil : snippet.keyword,
                detail: ItemDetail(text: expanded.text, metadata: metadata),
                actions: [
                    ItemAction("Paste Snippet", symbol: "doc.on.clipboard") { $0.paste(expanded.text, cursorOffsetFromEnd: expanded.cursorOffsetFromEnd) },
                    ItemAction("Copy Snippet", symbol: "doc.on.doc") { $0.copy(expanded.text) },
                    ItemAction("Edit Snippet", symbol: "pencil", shortcut: .command("e")) { $0.openSettings(.snippets, selecting: snippet.id) },
                    ItemAction("Delete Snippet", symbol: "trash", shortcut: .control("x"), isDestructive: true) {
                        env.snippets.delete(id: snippet.id); $0.refresh()
                    }
                ])
        }

        let create = ResultItem(id: "snippet:create", title: "Create Snippet", icon: .symbol("plus", .purple),
                                actions: [ItemAction("Create Snippet", symbol: "plus") { $0.openSettings(.snippets, selecting: env.snippets.add().id) }])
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
        let fq = FuzzyMatcher.Query(q)
        let links = environment.quickLinks.links.filter {
            q.isEmpty || FuzzyMatcher.bestScore(fq, candidates: [$0.name, $0.keyword, $0.urlTemplate]) != nil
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
