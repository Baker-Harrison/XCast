import AppKit
import SwiftUI
import XCastCore
import XCastKit

final class ClipboardScreen: LauncherScreen {
    let title = "Clipboard History"
    let searchPlaceholder = "Search clipboard history…"
    let showsDetailPane = true
    var onUpdate: (() -> Void)?
    private let environment: AppEnvironment
    private let index = ClipboardSearchIndex()
    private var entries: [ClipboardSearchIndex.Match] = []
    private var lastQuery: String?
    private var revision = -1
    private var task: Task<Void, Never>?
    private(set) var isLoading = false

    func didDisappear() {
        task?.cancel()
        task = nil
        lastQuery = nil
        entries = []
        isLoading = false
    }

    private static let relativeFormatter: RelativeDateTimeFormatter = { let f = RelativeDateTimeFormatter(); f.unitsStyle = .short; return f }()

    init(environment: AppEnvironment) { self.environment = environment }

    func sections(for query: String) -> [ResultSection] {
        let clipboard = environment.clipboard
        if lastQuery != query || revision != clipboard.revision {
            task?.cancel()
            lastQuery = query
            revision = clipboard.revision
            entries = []
            isLoading = true
            task = Task { [weak self, index, history = clipboard.history] in
                guard let result = try? await index.matches(in: history, query: query),
                      !Task.isCancelled, let self else { return }
                self.entries = result
                self.isLoading = false
                self.onUpdate?()
            }
        }
        if isLoading { return [] }
        if entries.isEmpty {
            let msg = environment.settings.clipboardHistoryEnabled ? (query.isEmpty ? "Copy something to get started" : "No matching entries") : "Clipboard history is turned off in Settings"
            return [ResultSection(id: "empty", title: nil, items: [ResultItem(id: "clipboard-empty", title: msg, icon: .symbol("doc.on.clipboard", .gray), actions: [])])]
        }
        let now = Date()
        return [
            ResultSection(id: "pinned", title: "Pinned", items: entries.filter(\.entry.isPinned).map { item($0, now: now) }),
            ResultSection(id: "recent", title: query.isEmpty ? "Recent" : "Results", items: entries.filter { !$0.entry.isPinned }.map { item($0, now: now) })
        ]
    }

    private func manageActions(_ entry: ClipboardEntry, includeClear: Bool = false) -> [ItemAction] {
        let cb = environment.clipboard
        var out = [
            ItemAction(entry.isPinned ? "Unpin Entry" : "Pin Entry", symbol: entry.isPinned ? "pin.slash" : "pin", shortcut: .commandShift("p")) { cb.togglePin(entry.id); $0.refresh() },
            ItemAction("Delete Entry", symbol: "trash", shortcut: .control("x"), isDestructive: true) { cb.remove(entry.id); $0.refresh() }
        ]
        if includeClear {
            out.append(ItemAction("Delete All Unpinned", symbol: "trash.fill", shortcut: .controlShift("x"), isDestructive: true) {
                $0.push(ConfirmScreen(title: "Clear History", message: "Delete all unpinned clipboard entries?", confirmTitle: "Delete All", icon: .symbol("trash.fill", .red)) { cb.clear(); $0.pop() })
            })
        }
        return out
    }

    private func item(_ match: ClipboardSearchIndex.Match, now: Date) -> ResultItem {
        let entry = match.entry
        let ago = Self.relativeFormatter.localizedString(for: entry.date, relativeTo: now)
        let baseMeta = (entry.sourceApp.map { [("Application", $0)] } ?? []) + [("Copied", ago)]
        if entry.isImage {
            let cb = environment.clipboard, path = cb.imageURL(for: entry)?.path
            let imgActions: [ItemAction] = path.map { p in [
                ItemAction("Paste to Active App", symbol: "doc.on.clipboard") { if let img = cb.image(for: entry) { $0.paste(img) } },
                ItemAction("Copy to Clipboard", symbol: "doc.on.doc") { if let img = cb.image(for: entry) { $0.copy(img) } },
                CommonActions.revealInFinder(p)
            ] } ?? []
            return ResultItem(id: "clip:\(entry.id)", title: match.title, icon: path.map { .preview($0) } ?? .symbol("photo", .purple), accessory: ago,
                              detail: ItemDetail(text: entry.text, metadata: baseMeta, previewPath: path), actions: imgActions + manageActions(entry))
        }
        let url = match.url
        let meta = baseMeta + [("Characters", "\(match.characters)"), ("Lines", "\(max(1, match.lines))")]
        var actions = [CommonActions.paste(entry.text), ItemAction("Copy to Clipboard", symbol: "doc.on.doc") { $0.copy(entry.text) }]
        if let url { actions.append(CommonActions.open(url, title: "Open in Browser")) }
        return ResultItem(id: "clip:\(entry.id)", title: match.title,
                          icon: entry.isPinned ? .symbol("pin.fill", .orange) : (url != nil ? .symbol("link", .blue) : .symbol("text.alignleft", .orange)),
                          accessory: ago, detail: ItemDetail(text: entry.text, metadata: meta), actions: actions + manageActions(entry, includeClear: true))
    }
}

final class SnippetsScreen: LauncherScreen {
    let title = "Snippets"
    let searchPlaceholder = "Search snippets…"
    let showsDetailPane = true
    var onUpdate: (() -> Void)?
    private let environment: AppEnvironment
    init(environment: AppEnvironment) { self.environment = environment }

    func sections(for query: String) -> [ResultSection] {
        let env = environment, q = query.trimmingCharacters(in: .whitespaces), fq = FuzzyMatcher.Query(q)
        let snippets = q.isEmpty ? env.snippets.snippets : env.snippets.snippets
            .compactMap { s in FuzzyMatcher.bestScore(fq, candidates: [s.name, s.keyword, s.text]).map { (s, $0) } }
            .sorted { $0.1 > $1.1 }.map(\.0)
        let ctx = PlaceholderContext(clipboard: NSPasteboard.general.string(forType: .string))
        let items = snippets.map { s -> ResultItem in
            let exp = PlaceholderExpander.expand(s.text, context: ctx)
            let meta = [("Name", s.name)] + (s.keyword.isEmpty ? [] : [("Keyword", s.keyword)])
            return ResultItem(id: "snippet:\(s.id)", title: s.name, subtitle: s.text.replacingOccurrences(of: "\n", with: " "),
                              icon: .symbol("text.quote", .purple), accessory: s.keyword.isEmpty ? nil : s.keyword,
                              detail: ItemDetail(text: exp.text, metadata: meta), actions: [
                                ItemAction("Paste Snippet", symbol: "doc.on.clipboard") { $0.paste(exp.text, cursorOffsetFromEnd: exp.cursorOffsetFromEnd) },
                                ItemAction("Copy Snippet", symbol: "doc.on.doc") { $0.copy(exp.text) },
                                ItemAction("Edit Snippet", symbol: "pencil", shortcut: .command("e")) { $0.openSettings(.snippets, selecting: s.id) },
                                ItemAction("Delete Snippet", symbol: "trash", shortcut: .control("x"), isDestructive: true) { env.snippets.delete(id: s.id); $0.refresh() }
                              ])
        }
        let create = ResultItem(id: "snippet:create", title: "Create Snippet", icon: .symbol("plus", .purple),
                                actions: [ItemAction("Create Snippet", symbol: "plus") { $0.openSettings(.snippets, selecting: env.snippets.add().id) }])
        return [ResultSection(id: "snippets", title: nil, items: items), ResultSection(id: "manage", title: nil, items: q.isEmpty || items.isEmpty ? [create] : [])]
    }
}

final class QuickLinksScreen: LauncherScreen {
    let title = "Quick Links"
    let searchPlaceholder = "Search quick links…"
    var onUpdate: (() -> Void)?
    private let environment: AppEnvironment
    init(environment: AppEnvironment) { self.environment = environment }

    static func item(for link: QuickLink, idPrefix: String) -> ResultItem {
        var actions: [ItemAction] = []
        if link.needsQuery {
            actions.append(ItemAction("Open Quick Link", symbol: "arrow.right") {
                $0.push(ArgumentScreen(title: link.name, placeholder: "Query", icon: .symbol("link", .teal), actionTitle: "Open with") { val, vm in
                    if let url = link.url(for: val) { vm.open(url) }
                })
            })
        } else if let url = link.url() {
            actions += [CommonActions.open(url, title: "Open Quick Link"), CommonActions.copy(url.absoluteString, title: "Copy URL")]
        }
        actions.append(ItemAction("Edit Quick Link", symbol: "pencil", shortcut: .command("e")) { $0.openSettings(.quickLinks, selecting: link.id) })
        return ResultItem(id: "\(idPrefix):\(link.id)", title: link.name, subtitle: link.urlTemplate, icon: .symbol("link", .teal),
                          accessory: link.keyword.isEmpty ? "Quick Link" : link.keyword, keywords: [link.keyword], actions: actions)
    }

    func sections(for query: String) -> [ResultSection] {
        let q = query.trimmingCharacters(in: .whitespaces), fq = FuzzyMatcher.Query(q)
        let links = environment.quickLinks.links.filter { q.isEmpty || FuzzyMatcher.bestScore(fq, candidates: [$0.name, $0.keyword, $0.urlTemplate]) != nil }
        return [ResultSection(id: "links", title: nil, items: links.map { Self.item(for: $0, idPrefix: "ql") })]
    }
}

final class EmojiScreen: LauncherScreen {
    let title = "Emoji & Symbols"
    let searchPlaceholder = "Search emoji…"
    var onUpdate: (() -> Void)?

    func sections(for query: String) -> [ResultSection] {
        let items = EmojiCatalog.search(query, limit: 250).map { e in
            ResultItem(id: "emoji:\(e.character)", title: e.name, icon: .text(e.character), actions: [
                ItemAction("Paste Emoji", symbol: "doc.on.clipboard") { $0.paste(e.character) },
                ItemAction("Copy Emoji", symbol: "doc.on.doc") { $0.copy(e.character, message: "Copied \(e.character)") },
                CommonActions.copy(e.name, title: "Copy Name", shortcut: .commandShift("n"))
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

    init(environment: AppEnvironment) { self.environment = environment }
    func didDisappear() { debounce?.cancel(); stopQuery() }

    func sections(for query: String) -> [ResultSection] {
        let text = query.trimmingCharacters(in: .whitespaces)
        if text != currentText { currentText = text; scheduleSearch(text) }
        guard !text.isEmpty else {
            return [ResultSection(id: "hint", title: nil, items: [ResultItem(id: "files-hint", title: "Type to search files", icon: .symbol("doc.text.magnifyingglass", .blue), actions: [])])]
        }
        let items = results.map { path -> ResultItem in
            let url = URL(fileURLWithPath: path)
            return ResultItem(id: "file:\(path)", title: url.lastPathComponent, subtitle: (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath,
                              icon: .file(path), actions: [CommonActions.open(url), CommonActions.revealInFinder(path), CommonActions.quickLook(path), CommonActions.openWith(path), CommonActions.copyPath(path)])
        }
        return [ResultSection(id: "files", title: isLoading && items.isEmpty ? "Searching…" : "Files", items: items)]
    }

    private func scheduleSearch(_ text: String) {
        debounce?.cancel(); stopQuery(); results = []
        guard !text.isEmpty else { isLoading = false; return }
        isLoading = true
        debounce = Task { [weak self] in try? await Task.sleep(for: .milliseconds(200)); if !Task.isCancelled { self?.startQuery(text) } }
    }

    private func startQuery(_ text: String) {
        let q = NSMetadataQuery()
        q.predicate = NSPredicate(format: "%K LIKE[cd] %@", NSMetadataItemFSNameKey, "*\(text)*")
        q.searchScopes = [environment.settings.fileSearchInHomeOnly ? NSMetadataQueryUserHomeScope : NSMetadataQueryLocalComputerScope]
        q.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemFSContentChangeDateKey, ascending: false)]
        observers = [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryGatheringProgress, .NSMetadataQueryDidUpdate].map {
            MainThread.observe($0, object: q) { [weak self] in self?.collect() }
        }
        metadataQuery = q; q.start()
    }

    private func collect() {
        guard let q = metadataQuery else { return }
        q.disableUpdates()
        results = (0..<min(q.resultCount, 60)).compactMap { (q.result(at: $0) as? NSMetadataItem)?.value(forAttribute: NSMetadataItemPathKey) as? String }
        q.enableUpdates()
        if !q.isGathering { isLoading = false }
        onUpdate?()
    }

    private func stopQuery() {
        metadataQuery?.stop(); metadataQuery = nil
        observers.forEach { NotificationCenter.default.removeObserver($0) }; observers = []
    }
}
