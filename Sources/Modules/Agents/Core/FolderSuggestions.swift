import Foundation
import XCastCore

public protocol DirectoryListing: Sendable {
    func subdirectories(of path: String) -> [String]
    func isDirectory(_ path: String) -> Bool
    func containsGitRepository(_ path: String) -> Bool
}

public struct FileSystemDirectories: DirectoryListing {
    public init() {}

    public func subdirectories(of path: String) -> [String] {
        let url = URL(fileURLWithPath: path)
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey]
        guard let children = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys) else { return [] }
        return children.compactMap { child in
            let values = try? child.resourceValues(forKeys: Set(keys))
            guard values?.isDirectory == true, values?.isPackage != true else { return nil }
            return child.path
        }
        .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    public func isDirectory(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    public func containsGitRepository(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: (path as NSString).appendingPathComponent(".git"))
    }
}

public struct FolderSuggestion: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        case recent, repository, directory, typed
    }

    public var path: String
    public var kind: Kind

    public var id: String { path }
    public var name: String { URL(fileURLWithPath: path).lastPathComponent }
    public var displayPath: String { (path as NSString).abbreviatingWithTildeInPath }
}

public struct FolderSuggester: Sendable {
    public static let defaultScanRoots = ["~/Developer", "~/Projects", "~/Code", "~/code", "~/src", "~/repos",
                                          "~/Documents/GitHub", "~/GitHub"]
    public let listing: DirectoryListing
    public let home: String

    public init(listing: DirectoryListing = FileSystemDirectories(), home: String = NSHomeDirectory()) {
        self.listing = listing
        self.home = home
    }

    public func expand(_ typed: String) -> String {
        guard typed.hasPrefix("~") else { return typed }
        return home + typed.dropFirst()
    }

    public func abbreviate(_ path: String) -> String {
        path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }

    public func discoverRepositories(roots: [String], depth: Int = 2) -> [String] {
        var found: [String] = []
        func walk(_ path: String, level: Int) {
            for child in listing.subdirectories(of: path) where !URL(fileURLWithPath: child).lastPathComponent.hasPrefix(".") {
                if listing.containsGitRepository(child) {
                    found.append(child)
                } else if level < depth {
                    walk(child, level: level + 1)
                }
            }
        }
        for root in roots.map(expand) where listing.isDirectory(root) { walk(root, level: 1) }
        return found
    }

    public func suggestions(for raw: String, recents: FrecencyStore, repositories: [String], limit: Int = 30,
                            now: Date = Date()) -> [FolderSuggestion] {
        let typed = raw.trimmingCharacters(in: .whitespaces)
        let recentPaths = recents.topIDs(limit: 50, now: now).filter(listing.isDirectory)
        if typed.isEmpty {
            let recent = recentPaths.prefix(8).map { FolderSuggestion(path: $0, kind: .recent) }
            let known = Set(recent.map(\.path))
            let repos = repositories.filter { !known.contains($0) }.prefix(limit - recent.count)
                .map { FolderSuggestion(path: $0, kind: .repository) }
            return recent + repos
        }
        if typed.hasPrefix("/") || typed.hasPrefix("~") {
            return completions(of: typed, limit: limit)
        }
        let query = FuzzyMatcher.Query(typed)
        var seen = Set<String>()
        var scored: [(FolderSuggestion, Double)] = []
        for (path, kind) in recentPaths.map({ ($0, FolderSuggestion.Kind.recent) }) + repositories.map({ ($0, .repository) })
        where seen.insert(path).inserted {
            let name = URL(fileURLWithPath: path).lastPathComponent
            guard let match = FuzzyMatcher.bestScore(query, title: name, keywords: [abbreviate(path)]) else { continue }
            scored.append((FolderSuggestion(path: path, kind: kind), match + 0.5 * recents.score(for: path, now: now)))
        }
        return scored.sorted { $0.1 == $1.1 ? $0.0.path < $1.0.path : $0.1 > $1.1 }.prefix(limit).map(\.0)
    }

    private func completions(of typed: String, limit: Int) -> [FolderSuggestion] {
        let expanded = expand(typed)
        var results: [FolderSuggestion] = []
        if typed.hasSuffix("/") {
            let base = String(expanded.dropLast()).isEmpty ? "/" : String(expanded.dropLast())
            if listing.isDirectory(base) { results.append(FolderSuggestion(path: base, kind: .typed)) }
            let children = listing.subdirectories(of: base).filter { !URL(fileURLWithPath: $0).lastPathComponent.hasPrefix(".") }
            results += children.prefix(limit - 1).map { FolderSuggestion(path: $0, kind: .directory) }
            return results
        }
        let parent = (expanded as NSString).deletingLastPathComponent
        let partial = (expanded as NSString).lastPathComponent.lowercased()
        if listing.isDirectory(expanded) { results.append(FolderSuggestion(path: expanded, kind: .typed)) }
        let children = listing.subdirectories(of: parent.isEmpty ? "/" : parent).filter { $0 != expanded }
        let showsHidden = partial.hasPrefix(".")
        let prefixed = children.filter { child in
            let name = URL(fileURLWithPath: child).lastPathComponent.lowercased()
            return name.hasPrefix(partial) && (showsHidden || !name.hasPrefix("."))
        }
        let fuzzy = children.filter { child in
            let name = URL(fileURLWithPath: child).lastPathComponent
            return !prefixed.contains(child) && !name.hasPrefix(".") && FuzzyMatcher.match(partial, in: name) != nil
        }
        results += (prefixed + fuzzy).prefix(limit - results.count).map { FolderSuggestion(path: $0, kind: .directory) }
        return results
    }

    public func completion(for typed: String, suggestion: FolderSuggestion) -> String {
        abbreviateIfTyped(typed, suggestion.path) + "/"
    }

    private func abbreviateIfTyped(_ typed: String, _ path: String) -> String {
        typed.hasPrefix("~") || !typed.hasPrefix("/") ? abbreviate(path) : path
    }
}
