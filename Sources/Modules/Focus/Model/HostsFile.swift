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

    static func strip(_ text: String) -> String {
        var text = text
        for (open, close) in [(begin, end), (legacyBegin, legacyEnd)] {
            while let a = text.range(of: open) {
                guard let b = text.range(of: close, range: a.upperBound..<text.endIndex) else {
                    text = String(text[..<a.lowerBound])
                    break
                }
                var cut = b.upperBound
                if cut < text.endIndex, text[cut] == "\n" { cut = text.index(after: cut) }
                text.removeSubrange(a.lowerBound..<cut)
            }
        }
        return text
    }

    static func updated(_ original: String, sites: [String], enabled: Bool) -> String {
        var text = strip(original)
        var seen = Set<String>()
        let unique = sites.compactMap(normalize).flatMap(names).filter { seen.insert($0).inserted }
        guard enabled, !unique.isEmpty else {
            if text.hasSuffix("\n\n") { text.removeLast() }
            return text
        }
        if !text.hasSuffix("\n") { text.append("\n") }
        let entries = unique.map { "127.0.0.1 \($0)\n::1 \($0)\n" }.joined()
        return text + "\n\(begin)\n# Added by XCast Focus Timer for the current focus session.\n\(entries)\(end)\n"
    }

    static func markerIsPresent() -> Bool {
        (try? String(contentsOfFile: "/etc/hosts", encoding: .utf8))?.contains(begin) == true
    }
}
