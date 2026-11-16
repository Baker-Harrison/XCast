import Foundation

public struct EmojiEntry: Equatable, Hashable, Identifiable, Sendable {
    public let character: String
    public let name: String
    public var id: String { character }
}

/// All emoji the system knows about, derived from Unicode scalar properties,
/// so no data file needs to be bundled.
public enum EmojiCatalog {

    public static let all: [EmojiEntry] = build()

    public static func search(_ query: String, limit: Int = 300) -> [EmojiEntry] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return Array(all.prefix(limit)) }
        let words = q.split(separator: " ").map(String.init)
        var prefixMatches: [EmojiEntry] = []
        var otherMatches: [EmojiEntry] = []
        for entry in all {
            let name = entry.name.lowercased()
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
            0x1F600...0x1F64F, // emoticons
            0x1F910...0x1F9FF, // supplemental symbols & pictographs
            0x1F300...0x1F5FF, // misc symbols & pictographs
            0x1F680...0x1F6FF, // transport & map
            0x1FA70...0x1FAFF, // symbols & pictographs extended-A
            0x2600...0x26FF,   // misc symbols
            0x2700...0x27BF    // dingbats
        ]
        var result: [EmojiEntry] = []
        var seen = Set<String>()
        for range in ranges {
            for value in range {
                guard let scalar = Unicode.Scalar(value) else { continue }
                let props = scalar.properties
                guard props.isEmoji, let rawName = props.name else { continue }
                // Skip skin tone modifiers and regional indicators.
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
