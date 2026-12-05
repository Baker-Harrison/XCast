import Foundation

public struct EmojiEntry: Equatable, Hashable, Identifiable, Sendable {
    public let character: String
    public let name: String
    let searchName: String
    public var id: String { character }

    init(character: String, name: String) {
        self.character = character
        self.name = name
        self.searchName = name.lowercased()
    }
}

public enum EmojiCatalog {

    public static let all: [EmojiEntry] = build()

    public static func search(_ query: String, limit: Int = 300) -> [EmojiEntry] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return Array(all.prefix(limit)) }
        let words = q.split(separator: " ").map(String.init)
        var prefixMatches: [EmojiEntry] = []
        var otherMatches: [EmojiEntry] = []
        for entry in all {
            let name = entry.searchName
            guard words.allSatisfy({ name.contains($0) }) else { continue }
            if name.hasPrefix(q) || name.contains(" " + q) {
                prefixMatches.append(entry)
            } else {
                otherMatches.append(entry)
            }
        }
        return Array((prefixMatches + otherMatches).prefix(limit))
    }

    private static func build() -> [EmojiEntry] {
        let ranges: [ClosedRange<UInt32>] = [
            0x1F600...0x1F64F,
            0x1F910...0x1F9FF,
            0x1F300...0x1F5FF,
            0x1F680...0x1F6FF,
            0x1FA70...0x1FAFF,
            0x2600...0x26FF,
            0x2700...0x27BF
        ]
        var result: [EmojiEntry] = []
        var seen = Set<String>()
        for range in ranges {
            for value in range {
                guard let scalar = Unicode.Scalar(value) else { continue }
                let props = scalar.properties
                guard props.isEmoji, let rawName = props.name else { continue }
                if props.isEmojiModifier { continue }
                var character = String(Character(scalar))
                if !props.isEmojiPresentation {
                    character += "\u{FE0F}"
                }
                guard seen.insert(character).inserted else { continue }
                result.append(EmojiEntry(character: character, name: rawName.capitalized))
            }
        }
        return result
    }
}
