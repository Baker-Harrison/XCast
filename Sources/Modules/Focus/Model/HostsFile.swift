import Foundation

enum HostsFile {
    static let begin = "# XCAST-FOCUS-BEGIN"
    static let end = "# XCAST-FOCUS-END"
    static let legacyBegin = "# TOMATO2-BEGIN"
    static let legacyEnd = "# TOMATO2-END"
    private static let allowedChars = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")

    static func normalize(_ raw: String) -> String? {
        var host = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if host.hasPrefix("http://") { host.removeFirst(7) }
        if host.hasPrefix("https://") { host.removeFirst(8) }
        if let slash = host.firstIndex(of: "/") { host = String(host[..<slash]) }
        if let colon = host.firstIndex(of: ":") { host = String(host[..<colon]) }
        host = host.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard host.contains("."), (3..<253).contains(host.count),
              host.unicodeScalars.allSatisfy({ allowedChars.contains($0) }),
              host != "localhost", !host.hasSuffix(".local"), !host.contains("..") else { return nil }
        return host
    }

    static func names(for host: String) -> [String] {
        let alt = host.hasPrefix("www.") ? String(host.dropFirst(4)) : "www." + host
        return alt == host ? [host] : [host, alt]
    }

    enum UpdateError: Error { case malformedBlock }

    static func strip(_ text: String) throws -> String {
        var result = "", expected: String?
        var remaining = text[...]
        while !remaining.isEmpty {
            let boundary = remaining.firstIndex(where: \.isNewline).map { remaining.index(after: $0) } ?? remaining.endIndex
            let line = remaining[..<boundary]
            remaining = remaining[boundary...]
            let marker = line.trimmingCharacters(in: .whitespacesAndNewlines)
            switch marker {
            case begin, legacyBegin:
                guard expected == nil else { throw UpdateError.malformedBlock }
                expected = marker == begin ? end : legacyEnd
            case end, legacyEnd:
                guard expected == marker else { throw UpdateError.malformedBlock }
                expected = nil
            default:
                if expected == nil { result += line }
            }
        }
        guard expected == nil else { throw UpdateError.malformedBlock }
        return result
    }

    static func updated(_ original: String, sites: [String], enabled: Bool) throws -> String {
        var text = try strip(original)
        var seen = Set<String>()
        let unique = sites.compactMap(normalize).flatMap(names).filter { seen.insert($0).inserted }
        guard enabled, !unique.isEmpty else { return text }
        if !text.isEmpty, text.last?.isNewline != true { text.append("\n") }
        let entries = unique.map { "127.0.0.1 \($0)\n::1 \($0)\n" }.joined()
        return text + "\(begin)\n# Added by XCast Focus Timer for the current focus session.\n\(entries)\(end)\n"
    }
}
