import Foundation

public actor ClipboardSearchIndex {
    public struct Match: Sendable {
        public let entry: ClipboardEntry
        public let title: String
        public let characters: Int
        public let lines: Int
        public let url: URL?
    }

    private struct Indexed {
        let original: String
        let text: Data
        let title: String
        let characters: Int
        let lines: Int
        let url: URL?
    }

    private var cache: [UUID: Indexed] = [:]
    public init() {}

    private static func fold(_ text: String) -> Data {
        Data(text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).utf8)
    }

    public func matches(in history: ClipboardHistory, query: String) throws -> [Match] {
        let needle = Self.fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        var pinned: [Match] = [], recent: [Match] = []
        let ids = Set(history.entries.map(\.id))
        cache = cache.filter { ids.contains($0.key) }
        for entry in history.entries {
            try Task.checkCancellation()
            let index: Indexed
            if let row = cache[entry.id], row.original == entry.text { index = row }
            else {
                index = Indexed(original: entry.text, text: Self.fold(entry.text), title: entry.title, characters: entry.text.count,
                                lines: entry.lineCount, url: URLDetector.url(from: entry.text))
                cache[entry.id] = index
            }
            guard needle.isEmpty || index.text.range(of: needle) != nil ||
                Self.fold(entry.sourceApp ?? "").range(of: needle) != nil else { continue }
            let match = Match(entry: entry, title: index.title, characters: index.characters, lines: index.lines, url: index.url)
            if entry.isPinned { pinned.append(match) } else { recent.append(match) }
        }
        return pinned + recent
    }
}
