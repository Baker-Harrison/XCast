import Foundation

public enum MarkdownBlock: Sendable, Equatable {
    case paragraph(String)
    case heading(String)
    case code(language: String, text: String)
}

public enum MarkdownBlocks {
    public static func split(_ text: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var code: [String]?
        var language = ""

        func flushParagraph() {
            let joined = paragraph.joined(separator: "\n").trimmingCharacters(in: .newlines)
            if !joined.isEmpty { blocks.append(.paragraph(joined)) }
            paragraph.removeAll()
        }

        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if let open = code {
                    blocks.append(.code(language: language, text: open.joined(separator: "\n")))
                    code = nil
                } else {
                    flushParagraph()
                    language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                    code = []
                }
            } else if code != nil {
                code?.append(line)
            } else if trimmed.hasPrefix("#"), let space = trimmed.firstIndex(of: " "), trimmed[..<space].allSatisfy({ $0 == "#" }) {
                flushParagraph()
                blocks.append(.heading(String(trimmed[space...]).trimmingCharacters(in: .whitespaces)))
            } else if trimmed.isEmpty {
                flushParagraph()
            } else {
                paragraph.append(line)
            }
        }
        if let open = code { blocks.append(.code(language: language, text: open.joined(separator: "\n"))) }
        flushParagraph()
        return blocks
    }
}
