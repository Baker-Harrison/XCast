import AppKit
import Combine
import XCastCore

@MainActor
final class SnippetStore: ObservableObject {
    @Published var snippets: [Snippet] {
        didSet {
            keywords = Self.extractKeywords(from: snippets)
            store.saveInBackground(snippets, to: SnippetStore.fileName)
        }
    }
    private(set) var keywords: [String]
    private let store: JSONFileStore
    private static let fileName = "snippets.json"

    init(store: JSONFileStore = JSONFileStore(directory: JSONFileStore.applicationSupportDirectory)) {
        self.store = store
        let loaded = store.load([Snippet].self, from: SnippetStore.fileName) ?? Snippet.examples
        snippets = loaded
        keywords = Self.extractKeywords(from: loaded)
    }

    private static func extractKeywords(from snippets: [Snippet]) -> [String] {
        snippets.map(\.keyword).filter { !$0.isEmpty }
    }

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

@MainActor
final class QuickLinkStore: ObservableObject {
    @Published var links: [QuickLink] {
        didSet { store.saveInBackground(links, to: QuickLinkStore.fileName) }
    }
    private let store: JSONFileStore
    private static let fileName = "quicklinks.json"

    init(store: JSONFileStore = JSONFileStore(directory: JSONFileStore.applicationSupportDirectory)) {
        self.store = store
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

    var searchLinks: [QuickLink] { links.filter(\.needsQuery) }
}

