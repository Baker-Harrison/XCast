import Foundation

public struct ClipboardEntry: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var text: String, date: Date, sourceApp: String?, isPinned: Bool, imageFileName: String?
    public var isImage: Bool { imageFileName != nil }
    public var lineCount: Int { text.split(omittingEmptySubsequences: true, whereSeparator: \.isNewline).count }

    public init(id: UUID = UUID(), text: String, date: Date = Date(), sourceApp: String? = nil, isPinned: Bool = false, imageFileName: String? = nil) {
        self.id = id; self.text = text; self.date = date; self.sourceApp = sourceApp; self.isPinned = isPinned; self.imageFileName = imageFileName
    }

    public var title: String {
        var rest = text[...]
        while !rest.isEmpty {
            let line = rest.prefix { !$0.isNewline }
            rest = line.endIndex == rest.endIndex ? rest[rest.endIndex...] : rest[rest.index(after: line.endIndex)...]
            let t = line.trimmingCharacters(in: .whitespaces)
            if !t.isEmpty { return t.count > 120 ? String(t.prefix(120)) + "…" : t }
        }
        return ""
    }
}

public struct ClipboardHistory: Codable, Equatable, Sendable {
    public private(set) var entries: [ClipboardEntry]
    public var limit: Int { didSet { trim() } }
    public static let maxTextLength = 200_000, maxTotalBytes = 16_000_000

    public init(entries: [ClipboardEntry] = [], limit: Int = 200) { self.entries = entries; self.limit = max(1, limit); trim() }
    public var referencedImageFiles: Set<String> { Set(entries.compactMap(\.imageFileName)) }
    public mutating func remove(id: UUID) { entries.removeAll { $0.id == id } }
    public mutating func clear(keepPinned: Bool = true) { entries = keepPinned ? entries.filter(\.isPinned) : [] }
    public mutating func togglePin(id: UUID) { if let i = entries.firstIndex(where: { $0.id == id }) { entries[i].isPinned.toggle() } }
    static func hasVisibleContent(_ text: String) -> Bool { text.unicodeScalars.contains { !CharacterSet.whitespacesAndNewlines.contains($0) } }
    static func fitsLimit(_ text: String) -> Bool { text.utf8.count <= maxTextLength || text.index(text.startIndex, offsetBy: maxTextLength + 1, limitedBy: text.endIndex) == nil }

    @discardableResult
    public mutating func add(_ text: String, sourceApp: String? = nil, date: Date = Date()) -> Bool {
        guard Self.hasVisibleContent(text), Self.fitsLimit(text) else { return false }
        upsert({ !$0.isImage && $0.text == text }, make: { ClipboardEntry(text: text, date: date, sourceApp: sourceApp) }, sourceApp: sourceApp, date: date)
        return true
    }

    @discardableResult
    public mutating func addImage(fileName: String, summary: String, sourceApp: String? = nil, date: Date = Date()) -> Bool {
        upsert({ $0.imageFileName == fileName }, make: { ClipboardEntry(text: summary, date: date, sourceApp: sourceApp, imageFileName: fileName) }, sourceApp: sourceApp, date: date)
        return true
    }

    public func search(_ query: String) -> [ClipboardEntry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let f = q.isEmpty ? entries : entries.filter {
            $0.text.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil || $0.sourceApp?.range(of: q, options: .caseInsensitive) != nil
        }
        return f.filter(\.isPinned) + f.filter { !$0.isPinned }
    }

    private mutating func upsert(_ predicate: (ClipboardEntry) -> Bool, make: () -> ClipboardEntry, sourceApp: String?, date: Date) {
        if let i = entries.firstIndex(where: predicate) {
            var e = entries.remove(at: i); e.date = date; if let sourceApp { e.sourceApp = sourceApp }; entries.insert(e, at: 0)
        } else { entries.insert(make(), at: 0) }
        trim()
    }

    private mutating func trim() {
        var unpinned = 0, bytes = 0
        entries = entries.filter { e in
            bytes += e.text.utf8.count; if e.isPinned { return true }
            unpinned += 1; return unpinned <= limit && bytes <= Self.maxTotalBytes
        }
    }
}

public struct ClipboardIgnoreList: Equatable, Sendable {
    private let names: Set<String>
    public init(parsing rawValue: String) {
        names = Set(rawValue.split { $0 == "," || $0.isNewline }.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty })
    }
    public func ignores(appNamed name: String?) -> Bool { name.map { names.contains($0.trimmingCharacters(in: .whitespaces).lowercased()) } ?? false }
}
