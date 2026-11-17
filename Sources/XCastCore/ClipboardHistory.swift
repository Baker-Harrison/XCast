import Foundation

public struct ClipboardEntry: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var text: String
    public var date: Date
    public var sourceApp: String?
    public var isPinned: Bool
    public var imageFileName: String?

    public init(id: UUID = UUID(), text: String, date: Date = Date(), sourceApp: String? = nil, isPinned: Bool = false,
                imageFileName: String? = nil) {
        self.imageFileName = imageFileName
        self.id = id
        self.text = text
        self.date = date
        self.sourceApp = sourceApp
        self.isPinned = isPinned
    }

    public var isImage: Bool { imageFileName != nil }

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

public struct ClipboardHistory: Codable, Equatable, Sendable {
    public private(set) var entries: [ClipboardEntry]
    public var limit: Int {
        didSet { trim() }
    }

    public static let maxTextLength = 200_000
    public static let maxTotalBytes = 16_000_000

    public init(entries: [ClipboardEntry] = [], limit: Int = 200) {
        self.entries = entries
        self.limit = max(1, limit)
        trim()
    }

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

    @discardableResult
    public mutating func addImage(fileName: String, summary: String, sourceApp: String? = nil, date: Date = Date()) -> Bool {
        if let index = entries.firstIndex(where: { $0.imageFileName == fileName }) {
            var existing = entries.remove(at: index)
            existing.date = date
            if let sourceApp { existing.sourceApp = sourceApp }
            entries.insert(existing, at: 0)
        } else {
            entries.insert(ClipboardEntry(text: summary, date: date, sourceApp: sourceApp, imageFileName: fileName), at: 0)
        }
        trim()
        return true
    }

    public var referencedImageFiles: Set<String> {
        Set(entries.compactMap(\.imageFileName))
    }

    static func hasVisibleContent(_ text: String) -> Bool {
        text.unicodeScalars.contains { !CharacterSet.whitespacesAndNewlines.contains($0) }
    }

    static func fitsLimit(_ text: String) -> Bool {
        if text.utf8.count <= maxTextLength { return true }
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
        var bytes = 0
        entries = entries.filter { entry in
            bytes += entry.text.utf8.count
            if entry.isPinned { return true }
            unpinnedSeen += 1
            return unpinnedSeen <= limit && bytes <= Self.maxTotalBytes
        }
    }
}
