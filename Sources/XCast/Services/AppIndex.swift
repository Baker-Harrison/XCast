import AppKit

struct AppEntry: Hashable, Sendable {
    let path: String
    let name: String
    let bundleIdentifier: String?
    let alternateName: String?
}

@MainActor
final class AppIndex {
    private(set) var apps: [AppEntry] = [] { didSet { version &+= 1 } }
    private(set) var version = 0
    private var lastReload: Date = .distantPast
    private var isReloading = false
    var onChange: (() -> Void)?

    func reloadIfStale(maxAge: TimeInterval = 60) {
        if Date().timeIntervalSince(lastReload) > maxAge { reload() }
    }

    func reload() {
        guard !isReloading else { return }
        isReloading = true
        lastReload = Date()
        let known = Dictionary(apps.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let found = AppIndex.scan(known: known)
            Task { @MainActor in
                guard let self else { return }
                self.isReloading = false
                guard found != self.apps else { return }
                self.apps = found
                self.onChange?()
            }
        }
    }

    nonisolated private static var searchDirectories: [URL] {
        [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/System/Applications"),
            URL(fileURLWithPath: "/System/Library/CoreServices/Applications"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
            URL(string: "file:///System/Cryptexes/App/System/Applications")
        ].compactMap { $0 }
    }

    nonisolated static func scan(known: [String: AppEntry] = [:]) -> [AppEntry] {
        var results: [String: AppEntry] = [:], seenBundleIDs = Set<String>()

        func consider(_ url: URL) {
            let path = url.resolvingSymlinksInPath().path
            guard results[path] == nil else { return }
            if let cached = known[path], let id = cached.bundleIdentifier {
                guard seenBundleIDs.insert(id).inserted else { return }
                results[path] = cached; return
            }
            let bundleID = (NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist", isDirectory: false))?["CFBundleIdentifier"] as? String)
            if let bundleID, !seenBundleIDs.insert(bundleID).inserted { return }
            let fileName = url.deletingPathExtension().lastPathComponent
            let localized = FileManager.default.displayName(atPath: url.path)
            let name = localized.hasSuffix(".app") ? String(localized.dropLast(4)) : localized
            results[path] = AppEntry(path: path, name: name.isEmpty ? fileName : name,
                                     bundleIdentifier: bundleID, alternateName: fileName == name ? nil : fileName)
        }

        func walk(_ dir: URL, depth: Int) {
            guard let contents = try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { return }
            for url in contents {
                if url.pathExtension == "app" { consider(url) }
                else if depth < 2, (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { walk(url, depth: depth + 1) }
            }
        }

        searchDirectories.forEach { walk($0, depth: 0) }
        consider(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))

        return results.values.sorted {
            let order = $0.name.localizedCaseInsensitiveCompare($1.name)
            return order == .orderedSame ? $0.path < $1.path : order == .orderedAscending
        }
    }
}

@MainActor
enum IconCache {
    private static let cache: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.countLimit = 64; return c }()
    static func purge() { cache.removeAllObjects() }

    static func icon(forPath path: String) -> NSImage {
        if let cached = cache.object(forKey: path as NSString) { return cached }
        let image = NSWorkspace.shared.icon(forFile: path)
        image.size = NSSize(width: 64, height: 64)
        cache.setObject(image, forKey: path as NSString)
        return image
    }
}
