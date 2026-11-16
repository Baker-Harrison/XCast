import AppKit
import Combine
import XCastCore

/// Persisted list of snippets.
@MainActor
final class SnippetStore: ObservableObject {
    @Published var snippets: [Snippet] {
        didSet { store.saveInBackground(snippets, to: SnippetStore.fileName) }
    }
    private let store = JSONFileStore.applicationSupport
    private static let fileName = "snippets.json"

    init() {
        snippets = store.load([Snippet].self, from: SnippetStore.fileName) ?? Snippet.examples
    }

    var keywords: [String] { snippets.map(\.keyword).filter { !$0.isEmpty } }

    func snippet(forKeyword keyword: String) -> Snippet? {
        snippets.first { $0.keyword == keyword }
    }

    @discardableResult
    func add() -> Snippet {
        let snippet = Snippet(name: "New Snippet", keyword: "", text: "")
        snippets.append(snippet)
        return snippet
    }

    func delete(id: UUID) {
        snippets.removeAll { $0.id == id }
    }
}

/// Persisted list of quick links / web searches.
@MainActor
final class QuickLinkStore: ObservableObject {
    @Published var links: [QuickLink] {
        didSet { store.saveInBackground(links, to: QuickLinkStore.fileName) }
    }
    private let store = JSONFileStore.applicationSupport
    private static let fileName = "quicklinks.json"

    init() {
        links = store.load([QuickLink].self, from: QuickLinkStore.fileName) ?? QuickLink.defaults
    }

    @discardableResult
    func add() -> QuickLink {
        let link = QuickLink(name: "New Quick Link", keyword: "", urlTemplate: "https://example.com/search?q={query}")
        links.append(link)
        return link
    }

    func delete(id: UUID) {
        links.removeAll { $0.id == id }
    }

    /// Links that take a query, in user order – used for "Search the web" fallbacks.
    var searchLinks: [QuickLink] { links.filter(\.needsQuery) }
}

/// Usage tracking for ranking results.
@MainActor
final class FrecencyRecorder {
    private(set) var store: FrecencyStore
    private let files = JSONFileStore.applicationSupport
    private static let fileName = "frecency.json"

    init() {
        store = files.load(FrecencyStore.self, from: FrecencyRecorder.fileName) ?? FrecencyStore()
    }

    func record(_ id: String) {
        store.record(id)
        files.saveInBackground(store, to: FrecencyRecorder.fileName)
    }

    func remove(_ id: String) {
        store.remove(id)
        files.saveInBackground(store, to: FrecencyRecorder.fileName)
    }

    func score(for id: String) -> Double { store.score(for: id) }
}
