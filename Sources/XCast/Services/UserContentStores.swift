import AppKit
import Combine
import XCastCore
import XCastKit

@MainActor
final class SnippetStore: ObservableObject {
    @Published var snippets: [Snippet] {
        didSet { keywords = snippets.map(\.keyword).filter { !$0.isEmpty }; store.saveInBackground(snippets, to: "snippets.json") }
    }
    private(set) var keywords: [String]
    private let store: JSONFileStore

    init(store: JSONFileStore = JSONFileStore(directory: JSONFileStore.applicationSupportDirectory)) {
        self.store = store
        let loaded = store.load([Snippet].self, from: "snippets.json") ?? Snippet.examples
        snippets = loaded; keywords = loaded.map(\.keyword).filter { !$0.isEmpty }
    }

    func snippet(forKeyword keyword: String) -> Snippet? { snippets.first { $0.keyword == keyword } }
    @discardableResult func add() -> Snippet { let s = Snippet(name: "New Snippet", keyword: "", text: ""); snippets.append(s); return s }
    func delete(id: UUID) { snippets.removeAll { $0.id == id } }
}

@MainActor
final class QuickLinkStore: ObservableObject {
    @Published var links: [QuickLink] { didSet { store.saveInBackground(links, to: "quicklinks.json") } }
    private let store: JSONFileStore

    init(store: JSONFileStore = JSONFileStore(directory: JSONFileStore.applicationSupportDirectory)) {
        self.store = store; links = store.load([QuickLink].self, from: "quicklinks.json") ?? QuickLink.defaults
    }

    @discardableResult func add() -> QuickLink {
        let l = QuickLink(name: "New Quick Link", keyword: "", urlTemplate: "https://example.com/search?q={query}"); links.append(l); return l
    }
    func delete(id: UUID) { links.removeAll { $0.id == id } }
    var searchLinks: [QuickLink] { links.filter(\.needsQuery) }
}

@MainActor
final class UsageRecorder {
    private(set) var frecency: FrecencyStore
    private(set) var history: UsageHistory
    private let settings: AppSettings
    private let files: JSONFileStore
    private let previousApp: @MainActor () -> NSRunningApplication?

    init(settings: AppSettings, files: JSONFileStore = JSONFileStore(directory: JSONFileStore.applicationSupportDirectory),
         previousApp: @escaping @MainActor () -> NSRunningApplication? = { NSWorkspace.shared.frontmostApplication }) {
        self.settings = settings; self.files = files; self.previousApp = previousApp
        frecency = files.load(FrecencyStore.self, from: "frecency.json") ?? FrecencyStore()
        history = files.load(UsageHistory.self, from: "usage.json") ?? UsageHistory()
        if history.expireQueries(now: Date()) { files.saveInBackground(history, to: "usage.json") }
    }

    var isPersonalized: Bool { settings.personalizedRankingEnabled }
    func currentContext() -> UsageContext { UsageContext(frontApp: previousApp()?.bundleIdentifier) }
    func score(for id: String) -> Double { isPersonalized ? frecency.score(for: id) : 0 }
    func clearLearnedData() { frecency = FrecencyStore(); files.saveInBackground(frecency, to: "frecency.json"); history.clear(); files.saveInBackground(history, to: "usage.json") }

    func record(_ id: String, query: String) {
        guard isPersonalized else { return }
        frecency.record(id); files.saveInBackground(frecency, to: "frecency.json")
        let omitQuery = id == "open-url" || id.hasPrefix("quicklink-direct:") || id.hasPrefix("fallback:")
        history.record(id, query: omitQuery ? "" : query, context: currentContext()); files.saveInBackground(history, to: "usage.json")
    }

    func remove(_ id: String) {
        frecency.remove(id); history.remove(id)
        files.saveInBackground(frecency, to: "frecency.json"); files.saveInBackground(history, to: "usage.json")
    }

    func rankingSignals(query: String) -> (boosts: [String: Double], learned: [String: Double]) {
        isPersonalized ? history.rankingSignals(query: query, context: currentContext()) : ([:], [:])
    }
}
