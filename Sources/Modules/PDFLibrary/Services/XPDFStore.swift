import Foundation

@MainActor
final class XPDFStore {
    static let bundleID = "dev.xpdf.XPDF"

    static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Containers/\(bundleID)/Data/Library/Application Support/XPDF")
    }

    private let directory: URL
    private var cache: (stamp: [Date?], snapshot: XPDFLibrarySnapshot)?

    init(directory: URL = XPDFStore.defaultDirectory) {
        self.directory = directory
    }

    func recents() -> [RecentPDF] { snapshot().recents }
    func studySets() -> [StudySet] { snapshot().studySets }

    func snapshot() -> XPDFLibrarySnapshot {
        let libraryURL = directory.appending(path: "library.json")
        let sessionURL = directory.appending(path: "session.json")
        let stamp = [libraryURL, sessionURL].map {
            (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        }
        if let cache, cache.stamp == stamp { return cache.snapshot }
        let decoder = JSONDecoder()
        var snapshot = XPDFLibrarySnapshot()
        if let library = (try? Data(contentsOf: libraryURL)).flatMap({ try? decoder.decode(XPDFLibraryFile.self, from: $0) }) {
            snapshot.library = library
        }
        if let session = (try? Data(contentsOf: sessionURL)).flatMap({ try? decoder.decode(XPDFSessionFile.self, from: $0) }) {
            snapshot.session = session
        }
        cache = (stamp, snapshot)
        return snapshot
    }
}
