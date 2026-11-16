import AppKit
import XCastKit
import Combine
import Foundation

enum HostsFile {
    static let begin = "# XCAST-FOCUS-BEGIN"
    static let end = "# XCAST-FOCUS-END"
    static let legacyBegin = "# TOMATO2-BEGIN"
    static let legacyEnd = "# TOMATO2-END"

    static func normalize(_ raw: String) -> String? {
        var host = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if host.hasPrefix("http://") { host.removeFirst(7) }
        if host.hasPrefix("https://") { host.removeFirst(8) }
        if let slash = host.firstIndex(of: "/") { host = String(host[..<slash]) }
        if let colon = host.firstIndex(of: ":") { host = String(host[..<colon]) }
        host = host.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard host.contains("."), host.count >= 3, host.count < 253 else { return nil }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")
        guard host.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        guard host != "localhost", !host.hasSuffix(".local"), !host.contains("..") else { return nil }
        return host
    }

    static func names(for host: String) -> [String] {
        var set: [String] = [host]
        if host.hasPrefix("www.") {
            set.append(String(host.dropFirst(4)))
        } else {
            set.append("www." + host)
        }
        var seen = Set<String>()
        return set.filter { seen.insert($0).inserted }
    }

    static func strip(_ text: String) -> String {
        var text = text
        for (open, close) in [(begin, end), (legacyBegin, legacyEnd)] {
            while true {
                guard let a = text.range(of: open) else { break }
                guard let b = text.range(of: close, range: a.upperBound..<text.endIndex) else {
                    text = String(text[..<a.lowerBound])
                    break
                }
                var cut = b.upperBound
                if cut < text.endIndex, text[cut] == "\n" {
                    cut = text.index(after: cut)
                }
                text.removeSubrange(a.lowerBound..<cut)
            }
        }
        return text
    }

    static func updated(_ original: String, sites: [String], enabled: Bool) -> String {
        var text = strip(original)
        let hosts = sites.compactMap(normalize).flatMap(names)
        var unique: [String] = []
        var seen = Set<String>()
        for host in hosts where seen.insert(host).inserted { unique.append(host) }
        guard enabled, !unique.isEmpty else {
            if text.hasSuffix("\n\n") { text.removeLast() }
            return text
        }
        if !text.hasSuffix("\n") { text.append("\n") }
        text.append("\n")
        text.append(begin)
        text.append("\n")
        text.append("# Added by XCast Focus Timer for the current focus session.\n")
        for host in unique {
            text.append("127.0.0.1 \(host)\n")
            text.append("::1 \(host)\n")
        }
        text.append(end)
        text.append("\n")
        return text
    }

    static func markerIsPresent() -> Bool {
        guard let text = try? String(contentsOfFile: "/etc/hosts", encoding: .utf8) else { return false }
        return text.contains(begin)
    }
}
