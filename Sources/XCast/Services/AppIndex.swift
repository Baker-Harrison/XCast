import AppKit

struct AppEntry: Hashable, Sendable {
    let path: String
    let name: String
    let bundleIdentifier: String?
    /// File name without `.app`, when it differs from the localized name.
    let alternateName: String?
}

/// Finds installed applications.
@MainActor
final class AppIndex {
    private(set) var apps: [AppEntry] = [] { didSet { version &+= 1 } }
    /// Changes whenever `apps` does, so callers can cache what they build from it.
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
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = AppIndex.scan()
            Task { @MainActor in
                guard let self else { return }
                self.apps = found
                self.isReloading = false
                self.onChange?()
            }
        }
    }

    nonisolated private static var searchDirectories: [URL] {
        let fm = FileManager.default
        var dirs = [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/System/Applications"),
            URL(fileURLWithPath: "/System/Library/CoreServices/Applications"),
            fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        ]
        if let cryptex = URL(string: "file:///System/Cryptexes/App/System/Applications") {
            dirs.append(cryptex) // Safari lives here on recent macOS
        }
        return dirs
    }

    nonisolated private static func scan() -> [AppEntry] {
        var results: [String: AppEntry] = [:]
        var seenBundleIDs = Set<String>()

        func consider(_ url: URL) {
            let path = url.resolvingSymlinksInPath().path
            guard results[path] == nil else { return }
            let bundle = Bundle(url: url)
            let bundleID = bundle?.bundleIdentifier
            if let bundleID {
                guard !seenBundleIDs.contains(bundleID) else { return }
                seenBundleIDs.insert(bundleID)
            }
            let fileName = url.deletingPathExtension().lastPathComponent
            let localized = FileManager.default.displayName(atPath: url.path)
            let name = localized.hasSuffix(".app") ? String(localized.dropLast(4)) : localized
            results[path] = AppEntry(path: path,
                                     name: name.isEmpty ? fileName : name,
                                     bundleIdentifier: bundleID,
                                     alternateName: fileName == name ? nil : fileName)
        }

        func walk(_ dir: URL, depth: Int) {
            guard let contents = try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { return }
            for url in contents {
                if url.pathExtension == "app" {
                    consider(url)
                } else if depth < 2,
                          (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    walk(url, depth: depth + 1)
                }
            }
        }

        for dir in searchDirectories { walk(dir, depth: 0) }
        consider(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))

        return results.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

/// Caches Finder icons so list scrolling stays smooth.
/// Bounded: file-search results would otherwise keep every icon ever shown in memory.
@MainActor
enum IconCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 500
        return c
    }()

    static func icon(forPath path: String) -> NSImage {
        if let cached = cache.object(forKey: path as NSString) { return cached }
        let image = NSWorkspace.shared.icon(forFile: path)
        image.size = NSSize(width: 64, height: 64)
        cache.setObject(image, forKey: path as NSString)
        return image
    }
}
