import Foundation

public struct EmojiEntry: Equatable, Hashable, Identifiable, Sendable {
    public let character: String, name: String
    let searchName: String
    public var id: String { character }
    init(character: String, name: String) { self.character = character; self.name = name; self.searchName = name.lowercased() }
}

public enum EmojiCatalog {
    public static let all: [EmojiEntry] = {
        let ranges: [ClosedRange<UInt32>] = [0x1F600...0x1F64F, 0x1F910...0x1F9FF, 0x1F300...0x1F5FF, 0x1F680...0x1F6FF, 0x1FA70...0x1FAFF, 0x2600...0x26FF, 0x2700...0x27BF]
        var result: [EmojiEntry] = [], seen = Set<String>()
        for range in ranges {
            for v in range {
                guard let s = Unicode.Scalar(v), s.properties.isEmoji, !s.properties.isEmojiModifier, let raw = s.properties.name else { continue }
                let ch = String(Character(s)) + (s.properties.isEmojiPresentation ? "" : "\u{FE0F}")
                if seen.insert(ch).inserted { result.append(EmojiEntry(character: ch, name: raw.capitalized)) }
            }
        }
        return result
    }()

    public static func search(_ query: String, limit: Int = 300) -> [EmojiEntry] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return Array(all.prefix(limit)) }
        let words = q.split(separator: " ").map(String.init)
        var prefix: [EmojiEntry] = [], other: [EmojiEntry] = []
        for e in all where words.allSatisfy({ e.searchName.contains($0) }) {
            if e.searchName.hasPrefix(q) || e.searchName.contains(" " + q) { prefix.append(e) } else { other.append(e) }
        }
        return Array((prefix + other).prefix(limit))
    }
}
