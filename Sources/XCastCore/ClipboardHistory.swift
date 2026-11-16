import Foundation

public struct ClipboardEntry: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var text: String
    public var date: Date
    public var sourceApp: String?
    public var isPinned: Bool

    public init(id: UUID = UUID(), text: String, date: Date = Date(), sourceApp: String? = nil, isPinned: Bool = false) {
        self.id = id
        self.text = text
        self.date = date
        self.sourceApp = sourceApp
        self.isPinned = isPinned
    }

    /// First non-empty line, collapsed and truncated for list display.
    public var title: String {
        let firstLine = text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? text.trimmingCharacters(in: .whitespacesAndNewlines)
        if firstLine.count > 120 { return String(firstLine.prefix(120)) + "…" }
        return firstLine
    }

    public var lineCount: Int { text.split(whereSeparator: \.isNewline).count }
}

/// Clipboard history with de-duplication, pinning and a size limit.
public struct ClipboardHistory: Codable, Equatable, Sendable {
    public private(set) var entries: [ClipboardEntry]
    public var limit: Int {
        didSet { trim() }
    }

    /// Longest text that will be stored (in characters).
    public static let maxTextLength = 200_000

    public init(entries: [ClipboardEntry] = [], limit: Int = 200) {
        self.entries = entries
        self.limit = max(1, limit)
        trim()
    }

    /// Adds text to the top of the history. Re-copying existing text moves it
    /// to the top instead of duplicating it. Returns `false` if ignored.
    @discardableResult
    public mutating func add(_ text: String, sourceApp: String? = nil, date: Date = Date()) -> Bool {
        guard Self.hasVisibleContent(text), Self.fitsLimit(text) else { return false }

        if let index = entries.firstIndex(where: { $0.text == text }) {
            var existing = entries.remove(at: index)
            existing.date = date
            if let sourceApp { existing.sourceApp = sourceApp }
            entries.insert(existing, at: 0)
        } else {
            entries.insert(ClipboardEntry(text: text, date: date, sourceApp: sourceApp), at: 0)
        }
        trim()
        return true
    }

    /// Same answer as `!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty`, but stops at
    /// the first visible character instead of copying a possibly huge string.
    static func hasVisibleContent(_ text: String) -> Bool {
        text.unicodeScalars.contains { !CharacterSet.whitespacesAndNewlines.contains($0) }
    }

    /// Same answer as `text.count <= maxTextLength`, counting characters only up to the limit.
    static func fitsLimit(_ text: String) -> Bool {
        if text.utf8.count <= maxTextLength { return true } // a character is at least one byte
        return text.index(text.startIndex, offsetBy: maxTextLength + 1, limitedBy: text.endIndex) == nil
    }

    public mutating func remove(id: UUID) {
        entries.removeAll { $0.id == id }
    }

    public mutating func togglePin(id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].isPinned.toggle()
    }

    public mutating func clear(keepPinned: Bool = true) {
        entries = keepPinned ? entries.filter(\.isPinned) : []
    }

    /// Pinned entries first, then most recent first; filtered by `query`.
    public func search(_ query: String) -> [ClipboardEntry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let filtered: [ClipboardEntry]
        if q.isEmpty {
            filtered = entries
        } else {
            filtered = entries.filter {
                $0.text.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                    || ($0.sourceApp?.range(of: q, options: .caseInsensitive) != nil)
            }
        }
        return filtered.filter(\.isPinned) + filtered.filter { !$0.isPinned }
    }

    private mutating func trim() {
        var unpinnedSeen = 0
        entries = entries.filter { entry in
            if entry.isPinned { return true }
            unpinnedSeen += 1
            return unpinnedSeen <= limit
        }
    }
}
