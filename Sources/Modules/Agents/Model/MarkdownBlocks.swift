import Foundation

public struct MarkdownListItem: Sendable, Equatable {
    public let marker: String
    public let text: String
}

public enum MarkdownBlock: Sendable, Equatable {
    case paragraph(String)
    case heading(String)
    case code(language: String, text: String)
    case table(header: [String], rows: [[String]])
    case list([MarkdownListItem])
}

public enum MarkdownBlocks {
    public static func split(_ text: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var tableLines: [String] = []
        var items: [MarkdownListItem] = []
        var code: [String]?
        var language = ""

        func flushParagraph() {
            let joined = paragraph.joined(separator: "\n").trimmingCharacters(in: .newlines)
            if !joined.isEmpty { blocks.append(.paragraph(joined)) }
            paragraph.removeAll()
        }

        func flushTable() {
            defer { tableLines.removeAll() }
            guard tableLines.count >= 2, isSeparatorRow(tableLines[1]) else {
                paragraph.append(contentsOf: tableLines)
                flushParagraph()
                return
            }
            let header = cells(tableLines[0])
            let rows = tableLines.dropFirst(2).map { row -> [String] in
                let values = cells(row)
                return (0..<header.count).map { $0 < values.count ? values[$0] : "" }
            }
            blocks.append(.table(header: header, rows: rows))
        }

        func flushList() {
            if !items.isEmpty { blocks.append(.list(items)) }
            items.removeAll()
        }

        func flushOpenBlocks() {
            flushParagraph()
            flushTable()
            flushList()
        }

        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if let open = code {
                    blocks.append(.code(language: language, text: open.joined(separator: "\n")))
                    code = nil
                } else {
                    flushOpenBlocks()
                    language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                    code = []
                }
            } else if code != nil {
                code?.append(line)
            } else if trimmed.hasPrefix("|") {
                flushParagraph()
                flushList()
                tableLines.append(trimmed)
            } else if let item = listItem(trimmed) {
                flushParagraph()
                flushTable()
                items.append(item)
            } else if trimmed.hasPrefix("#"), let space = trimmed.firstIndex(of: " "), trimmed[..<space].allSatisfy({ $0 == "#" }) {
                flushOpenBlocks()
                blocks.append(.heading(String(trimmed[space...]).trimmingCharacters(in: .whitespaces)))
            } else if trimmed.isEmpty {
                flushOpenBlocks()
            } else {
                flushTable()
                flushList()
                paragraph.append(line)
            }
        }
        if let open = code { blocks.append(.code(language: language, text: open.joined(separator: "\n"))) }
        flushOpenBlocks()
        return blocks
    }

    private static func cells(_ row: String) -> [String] {
        var body = Substring(row)
        if body.hasPrefix("|") { body = body.dropFirst() }
        if body.hasSuffix("|") { body = body.dropLast() }
        return body.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func isSeparatorRow(_ row: String) -> Bool {
        let values = cells(row)
        return !values.isEmpty && values.allSatisfy { value in
            let dashes = value.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            return !dashes.isEmpty && dashes.allSatisfy { $0 == "-" }
        }
    }

    private static func listItem(_ line: String) -> MarkdownListItem? {
        if let first = line.first, "-*+".contains(first), line.dropFirst().first == " " {
            return MarkdownListItem(marker: "•", text: String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces))
        }
        let digits = line.prefix { $0.isNumber }
        guard !digits.isEmpty, digits.count <= 3 else { return nil }
        let rest = line.dropFirst(digits.count)
        guard rest.hasPrefix(". ") || rest.hasPrefix(") ") else { return nil }
        return MarkdownListItem(marker: "\(digits).", text: String(rest.dropFirst(2)).trimmingCharacters(in: .whitespaces))
    }
}
