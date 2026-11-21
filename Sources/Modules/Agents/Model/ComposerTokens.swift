import Foundation
import XCastCore

public struct SlashCommand: Codable, Sendable, Equatable, Identifiable {
    public var name: String
    public var summary: String
    public var argumentHint: String

    public var id: String { name }
    public var isSkill: Bool { summary.hasSuffix("(user)") || summary.hasPrefix("(") || name.contains(":") }

    public var cleanSummary: String {
        var text = summary
        if text.hasSuffix(" (user)") { text = String(text.dropLast(7)) }
        if text.hasPrefix("("), let close = text.firstIndex(of: ")") { text = String(text[text.index(after: close)...]) }
        return text.trimmingCharacters(in: .whitespaces)
    }

    public static func decode(initializeResponse response: JSONValue) -> [SlashCommand] {
        (response["commands"]?.array ?? []).compactMap { entry in
            guard let name = entry["name"]?.string, !name.hasPrefix("_") else { return nil }
            let summary = entry["description"]?.string ?? ""
            guard !summary.hasPrefix("(removed)"), !summary.hasPrefix("Renamed to") else { return nil }
            return SlashCommand(name: name, summary: summary, argumentHint: entry["argumentHint"]?.string ?? "")
        }
    }

    public static func matching(_ query: String, in commands: [SlashCommand], limit: Int = 8) -> [SlashCommand] {
        let needle = query.lowercased()
        guard !needle.isEmpty else { return Array(commands.prefix(limit)) }
        let prepared = FuzzyMatcher.Query(needle)
        let scored = commands.compactMap { command -> (SlashCommand, Double)? in
            let name = command.name.lowercased()
            let shortName = name.split(separator: ":").last.map(String.init) ?? name
            if name.hasPrefix(needle) || shortName.hasPrefix(needle) { return (command, 10 - Double(name.count) / 100) }
            guard let score = FuzzyMatcher.bestScore(prepared, title: command.name, keywords: [command.cleanSummary]) else { return nil }
            return (command, score)
        }
        return scored.sorted { $0.1 == $1.1 ? $0.0.name < $1.0.name : $0.1 > $1.1 }.prefix(limit).map(\.0)
    }
}

public struct ComposerTrigger: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case command
        case file
    }

    public var kind: Kind
    public var query: String
    public var range: NSRange

    public static func detect(in text: String, cursor: Int) -> ComposerTrigger? {
        let characters = text as NSString
        guard cursor >= 0, cursor <= characters.length else { return nil }
        var start = cursor
        while start > 0 {
            let previous = characters.character(at: start - 1)
            if let scalar = Unicode.Scalar(previous), CharacterSet.whitespacesAndNewlines.contains(scalar) { break }
            start -= 1
        }
        guard start < cursor else { return nil }
        let token = characters.substring(with: NSRange(location: start, length: cursor - start))
        if token.hasPrefix("/"), characters.substring(to: start).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return ComposerTrigger(kind: .command, query: String(token.dropFirst()), range: NSRange(location: start, length: cursor - start))
        }
        if token.hasPrefix("@") {
            return ComposerTrigger(kind: .file, query: String(token.dropFirst()), range: NSRange(location: start, length: cursor - start))
        }
        return nil
    }

    public func applying(_ replacement: String, to text: String) -> (text: String, cursor: Int) {
        let updated = (text as NSString).replacingCharacters(in: range, with: replacement)
        return (updated, range.location + (replacement as NSString).length)
    }
}

public enum FileMentions {
    public static let skippedDirectories: Set<String> = [".git", ".build", "node_modules", "build", "DerivedData", ".next", "dist", "Pods", ".swiftpm"]

    public static func rank(_ query: String, in paths: [String], limit: Int = 8) -> [String] {
        guard !query.isEmpty else { return Array(paths.prefix(limit)) }
        let prepared = FuzzyMatcher.Query(query)
        let scored = paths.compactMap { path -> (String, Double)? in
            let name = (path as NSString).lastPathComponent
            let nameScore = FuzzyMatcher.match(prepared, in: name).map { $0.score + 0.5 }
            let pathScore = FuzzyMatcher.match(prepared, in: path)?.score
            guard let best = [nameScore, pathScore].compactMap({ $0 }).max() else { return nil }
            return (path, best - Double(path.count) / 2000)
        }
        return scored.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }.prefix(limit).map(\.0)
    }

    public static func mention(_ path: String) -> String {
        path.contains(" ") ? "@\"\(path)\"" : "@\(path)"
    }
}
