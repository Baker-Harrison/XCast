import Foundation

struct SourceFile {
    let path: String
    let lines: [String]

    var name: String { (path as NSString).lastPathComponent }
    var module: String? {
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count > 2, parts[0] == "Sources" else { return nil }
        return parts[1] == "Modules" ? parts[2] : parts[1]
    }
}

enum SourceTree {
    static let root: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    static func files(under directories: [String], extensions: Set<String>) -> [SourceFile] {
        var found: [SourceFile] = []
        for directory in directories {
            let base = root.appendingPathComponent(directory)
            guard let walker = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in walker where extensions.contains(url.pathExtension) {
                guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
                let relative = String(url.path.dropFirst(root.path.count + 1))
                found.append(SourceFile(path: relative, lines: text.components(separatedBy: "\n")))
            }
        }
        return found.sorted { $0.path < $1.path }
    }

    static var swiftSources: [SourceFile] { files(under: ["Sources"], extensions: ["swift"]) }
    static var swiftTests: [SourceFile] { files(under: ["Tests"], extensions: ["swift"]) }
    static var codeFiles: [SourceFile] {
        files(under: ["Sources", "Tests", "scripts"], extensions: ["swift", "c", "h", "sh"])
    }

    static func trackedPaths() -> [String] {
        var paths: [String] = []
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return paths }
        for case let url as URL in walker {
            let relative = String(url.path.dropFirst(root.path.count + 1))
            if relative.hasPrefix(".build") || relative.hasPrefix("build") || relative.hasPrefix(".git/") { 
                walker.skipDescendants()
                continue
            }
            paths.append(relative)
        }
        return paths
    }
}
