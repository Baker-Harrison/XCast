import Foundation

public struct Snippet: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var keyword: String
    public var text: String

    public init(id: UUID = UUID(), name: String, keyword: String = "", text: String) {
        self.id = id
        self.name = name
        self.keyword = keyword
        self.text = text
    }

    public static let examples: [Snippet] = [
        Snippet(name: "Current Date", keyword: ";date", text: "{date}"),
        Snippet(name: "Email Sign-off", keyword: ";sig", text: "Best regards,\n{cursor}"),
        Snippet(name: "Shrug", keyword: ";shrug", text: "¯\\_(ツ)_/¯")
    ]
}

public struct PlaceholderContext {
    public var date: Date
    public var clipboard: String?
    public var timeZone: TimeZone
    public var locale: Locale

    public init(date: Date = Date(), clipboard: String? = nil, timeZone: TimeZone = .current, locale: Locale = .current) {
        self.date = date
        self.clipboard = clipboard
        self.timeZone = timeZone
        self.locale = locale
    }
}

public struct ExpandedSnippet: Equatable {
    public let text: String
    public let cursorOffsetFromEnd: Int?
}

public enum PlaceholderExpander {

    public static func expand(_ template: String, context: PlaceholderContext = PlaceholderContext()) -> ExpandedSnippet {
        var output = ""
        var cursorIndex: Int?
        var i = template.startIndex

        while i < template.endIndex {
            let ch = template[i]
            if ch == "{", let close = template[i...].firstIndex(of: "}") {
                let token = String(template[template.index(after: i)..<close])
                if token == "cursor" {
                    if cursorIndex == nil { cursorIndex = output.count }
                    i = template.index(after: close)
                    continue
                }
                if let value = resolve(token, context: context) {
                    output += value
                    i = template.index(after: close)
                    continue
                }
            }
            output.append(ch)
            i = template.index(after: i)
        }

        let offset = cursorIndex.map { output.count - $0 }
        return ExpandedSnippet(text: output, cursorOffsetFromEnd: offset)
    }

    static func resolve(_ token: String, context: PlaceholderContext) -> String? {
        let formatter = DateFormatter()
        formatter.locale = context.locale
        formatter.timeZone = context.timeZone

        switch token {
        case "date":
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
            return formatter.string(from: context.date)
        case "time":
            formatter.dateStyle = .none
            formatter.timeStyle = .short
            return formatter.string(from: context.date)
        case "datetime":
            formatter.dateStyle = .medium
            formatter.timeStyle = .short
            return formatter.string(from: context.date)
        case "day":
            formatter.dateFormat = "EEEE"
            return formatter.string(from: context.date)
        case "clipboard":
            return context.clipboard ?? ""
        case "uuid":
            return UUID().uuidString
        default:
            if token.hasPrefix("date:") {
                let format = String(token.dropFirst(5))
                guard !format.isEmpty else { return nil }
                formatter.dateFormat = format
                return formatter.string(from: context.date)
            }
            return nil
        }
    }
}

public struct KeywordBuffer {
    public private(set) var buffer: String = ""
    public let maxLength: Int

    public init(maxLength: Int = 64) {
        self.maxLength = maxLength
    }

    public mutating func append(_ characters: String, keywords: [String]) -> String? {
        buffer += characters
        if buffer.count > maxLength {
            buffer = String(buffer.suffix(maxLength))
        }
        let match = keywords
            .filter { !$0.isEmpty && buffer.hasSuffix($0) }
            .max { $0.count < $1.count }
        if match != nil { buffer = "" }
        return match
    }

    public mutating func deleteBackward() {
        if !buffer.isEmpty { buffer.removeLast() }
    }

    public mutating func reset() {
        buffer = ""
    }
}
