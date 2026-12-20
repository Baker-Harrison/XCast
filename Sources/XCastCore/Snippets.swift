import Foundation

public struct Snippet: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID, name: String, keyword: String, text: String
    public init(id: UUID = UUID(), name: String, keyword: String = "", text: String) { self.id = id; self.name = name; self.keyword = keyword; self.text = text }
    public static let examples = [
        Snippet(name: "Current Date", keyword: ";date", text: "{date}"),
        Snippet(name: "Email Sign-off", keyword: ";sig", text: "Best regards,\n{cursor}"),
        Snippet(name: "Shrug", keyword: ";shrug", text: "¯\\_(ツ)_/¯")
    ]
}

public struct PlaceholderContext {
    public var date: Date, clipboard: String?, timeZone: TimeZone, locale: Locale
    public init(date: Date = Date(), clipboard: String? = nil, timeZone: TimeZone = .current, locale: Locale = .current) {
        self.date = date; self.clipboard = clipboard; self.timeZone = timeZone; self.locale = locale
    }
}

public struct ExpandedSnippet: Equatable { public let text: String, cursorOffsetFromEnd: Int? }

public enum PlaceholderExpander {
    public static func expand(_ template: String, context: PlaceholderContext = PlaceholderContext()) -> ExpandedSnippet {
        var out = "", cursor: Int?, i = template.startIndex
        while i < template.endIndex {
            if template[i] == "{", let close = template[i...].firstIndex(of: "}") {
                let tok = String(template[template.index(after: i)..<close])
                if tok == "cursor" { cursor = cursor ?? out.count; i = template.index(after: close); continue }
                if let val = resolve(tok, context: context) { out += val; i = template.index(after: close); continue }
            }
            out.append(template[i]); i = template.index(after: i)
        }
        return ExpandedSnippet(text: out, cursorOffsetFromEnd: cursor.map { out.count - $0 })
    }

    private static func resolve(_ token: String, context c: PlaceholderContext) -> String? {
        func fmt(d: DateFormatter.Style = .none, t: DateFormatter.Style = .none, custom: String? = nil) -> String {
            let f = DateFormatter(); f.locale = c.locale; f.timeZone = c.timeZone
            if let custom { f.dateFormat = custom } else { f.dateStyle = d; f.timeStyle = t }
            return f.string(from: c.date)
        }
        switch token {
        case "clipboard": return c.clipboard ?? ""
        case "uuid": return UUID().uuidString
        case "date": return fmt(d: .medium)
        case "time": return fmt(t: .short)
        case "datetime": return fmt(d: .medium, t: .short)
        case "day": return fmt(custom: "EEEE")
        default: guard token.hasPrefix("date:"), token.count > 5 else { return nil }; return fmt(custom: String(token.dropFirst(5)))
        }
    }
}

public struct KeywordBuffer {
    public private(set) var buffer = ""
    public let maxLength: Int
    public init(maxLength: Int = 64) { self.maxLength = maxLength }
    public mutating func deleteBackward() { if !buffer.isEmpty { buffer.removeLast() } }
    public mutating func reset() { buffer = "" }

    public mutating func append(_ characters: String, keywords: [String]) -> String? {
        buffer += characters
        if buffer.count > maxLength { buffer = String(buffer.suffix(maxLength)) }
        let match = keywords.filter { !$0.isEmpty && buffer.hasSuffix($0) }.max { $0.count < $1.count }
        if match != nil { buffer = "" }
        return match
    }
}
