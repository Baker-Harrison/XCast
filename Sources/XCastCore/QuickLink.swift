import Foundation

/// A named URL (or file path / app URL scheme), optionally with a `{query}`
/// placeholder. Typing `<keyword> <text>` in the root search runs it directly,
/// e.g. `gh swiftui` → GitHub search for "swiftui".
public struct QuickLink: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var keyword: String
    public var urlTemplate: String

    public init(id: UUID = UUID(), name: String, keyword: String, urlTemplate: String) {
        self.id = id
        self.name = name
        self.keyword = keyword
        self.urlTemplate = urlTemplate
    }

    public var needsQuery: Bool { urlTemplate.contains("{query}") }

    /// Builds the URL, percent-encoding the query.
    public func url(for query: String = "") -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#/;")
        let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? query
        let expanded = urlTemplate.replacingOccurrences(of: "{query}", with: encoded)
        if expanded.hasPrefix("/") || expanded.hasPrefix("~") {
            return URL(fileURLWithPath: (expanded as NSString).expandingTildeInPath)
        }
        return URL(string: expanded)
    }

    /// If `input` starts with this link's keyword followed by a space, returns the rest.
    public func argument(fromInput input: String) -> String? {
        guard !keyword.isEmpty else { return nil }
        let prefix = keyword.lowercased() + " "
        let lowered = input.lowercased()
        guard lowered.hasPrefix(prefix) else { return nil }
        let rest = input.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? nil : rest
    }

    public static let defaults: [QuickLink] = [
        QuickLink(name: "Search Google", keyword: "g", urlTemplate: "https://www.google.com/search?q={query}"),
        QuickLink(name: "Search DuckDuckGo", keyword: "ddg", urlTemplate: "https://duckduckgo.com/?q={query}"),
        QuickLink(name: "Search GitHub", keyword: "gh", urlTemplate: "https://github.com/search?q={query}"),
        QuickLink(name: "Search Wikipedia", keyword: "wiki", urlTemplate: "https://en.wikipedia.org/wiki/Special:Search?search={query}"),
        QuickLink(name: "Search YouTube", keyword: "yt", urlTemplate: "https://www.youtube.com/results?search_query={query}"),
        QuickLink(name: "Search Maps", keyword: "map", urlTemplate: "maps://?q={query}"),
        QuickLink(name: "Translate", keyword: "tr", urlTemplate: "https://translate.google.com/?sl=auto&tl=en&text={query}")
    ]
}

/// Heuristics for recognising URLs typed into the search bar.
public enum URLDetector {
    public static func url(from input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, !text.contains(" ") else { return nil }

        let lowered = text.lowercased()
        if lowered.hasPrefix("http://") || lowered.hasPrefix("https://") {
            guard let url = URL(string: text), url.host != nil else { return nil }
            return url
        }
        if lowered.hasPrefix("localhost:") {
            return URL(string: "http://" + text)
        }
        // domain.tld[/path]
        let hostPart = text.split(separator: "/", maxSplits: 1).first.map(String.init) ?? text
        let labels = hostPart.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, let tld = labels.last,
              commonTLDs.contains(tld.lowercased()),
              labels.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } })
        else { return nil }
        return URL(string: "https://" + text)
    }

    static let commonTLDs: Set<String> = [
        "com", "org", "net", "io", "dev", "app", "ai", "co", "me", "us", "uk", "de", "fr", "es", "it",
        "nl", "se", "no", "dk", "fi", "ch", "at", "be", "eu", "ca", "au", "nz", "jp", "cn", "in", "br",
        "edu", "gov", "info", "biz", "xyz", "so", "sh", "gg", "tv", "ly", "fm", "to", "cc", "ru", "pl"
    ]
}
