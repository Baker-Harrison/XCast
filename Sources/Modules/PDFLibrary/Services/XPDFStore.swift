import Foundation

@MainActor
final class XPDFStore {
    static let bundleID = "dev.xpdf.XPDF"

    static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Containers/\(bundleID)/Data/Library/Application Support/XPDF")
    }

    private struct Cache: Sendable {
        let stamp: [Date?]
        let snapshot: XPDFLibrarySnapshot
    }

    private let directory: URL
    private var cache: Cache?
    private var refreshTask: Task<Void, Never>?
    private var nextSearchCheck = Date.distantPast

    init(directory: URL = XPDFStore.defaultDirectory) {
        self.directory = directory
    }

    func recents() -> [RecentPDF] { snapshot().recents }
    func studySets() -> [StudySet] { snapshot().studySets }

    func snapshot() -> XPDFLibrarySnapshot {
        stopRefreshing()
        let loaded = Self.read(directory: directory, previous: cache)
        cache = loaded
        nextSearchCheck = Date().addingTimeInterval(2)
        return loaded.snapshot
    }

    func searchSnapshot(onChange: @escaping @MainActor () -> Void) -> XPDFLibrarySnapshot {
        refreshSearch(onChange: onChange)
        return cache?.snapshot ?? XPDFLibrarySnapshot()
    }

    @discardableResult
    func refreshSearch(onChange: @escaping @MainActor () -> Void = {}) -> Task<Void, Never>? {
        if let refreshTask { return refreshTask }
        guard Date() >= nextSearchCheck else { return nil }
        let directory = self.directory, previous = cache
        let task = Task { @MainActor [weak self] in
            let loaded = await Task.detached(priority: .utility) {
                Self.read(directory: directory, previous: previous)
            }.value
            guard let self, !Task.isCancelled else { return }
            let changed = self.cache?.snapshot != loaded.snapshot
            self.cache = loaded
            self.refreshTask = nil
            self.nextSearchCheck = Date().addingTimeInterval(2)
            if changed { onChange() }
        }
        refreshTask = task
        return task
    }

    func stopRefreshing() {
        refreshTask?.cancel()
        refreshTask = nil
        nextSearchCheck = .distantPast
    }

    nonisolated private static func read(directory: URL, previous: Cache?) -> Cache {
        let libraryURL = directory.appending(path: "library.json")
        let sessionURL = directory.appending(path: "session.json")
        let stamp = [libraryURL, sessionURL].map {
            (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        }
        if let previous, previous.stamp == stamp { return previous }
        let decoder = JSONDecoder()
        let library = (try? Data(contentsOf: libraryURL)).flatMap { try? decoder.decode(XPDFLibraryFile.self, from: $0) } ?? XPDFLibraryFile()
        let session = (try? Data(contentsOf: sessionURL)).flatMap { try? decoder.decode(XPDFSessionFile.self, from: $0) } ?? XPDFSessionFile()
        return Cache(stamp: stamp, snapshot: XPDFLibrarySnapshot(library: library, session: session))
    }
}
