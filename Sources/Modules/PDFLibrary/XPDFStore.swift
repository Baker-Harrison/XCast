import AppKit

/// Reads XPDF's library and Study Sets from its sandbox container. Read-only:
/// XPDF owns these files. Results are cached until the files change.
@MainActor
final class XPDFStore {
    struct PDF: Identifiable {
        let id: UUID
        let path: String
        let page: Int?
        let lastOpened: Date
        var name: String { URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent }
    }

    struct StudySet: Identifiable {
        let id: UUID
        let name: String
        let paths: [String]
    }

    static let bundleID = "dev.xpdf.XPDF"

    var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) }

    private let directory: URL
    private var cache: (stamp: [Date?], library: Library, session: Session)?

    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Containers/\(Self.bundleID)/Data/Library/Application Support/XPDF")
    }

    func recents() -> [PDF] {
        let (library, _) = load()
        let byID = Dictionary(library.entries.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return library.recents.compactMap { byID[$0] }.map {
            PDF(id: $0.id, path: $0.path, page: $0.viewState?.pageIndex, lastOpened: $0.lastOpened)
        }
    }

    func studySets() -> [StudySet] {
        let (library, session) = load()
        let paths = Dictionary(library.entries.map { ($0.id, $0.path) }, uniquingKeysWith: { a, _ in a })
        return session.studySets.map { set in
            StudySet(id: set.id, name: set.name, paths: set.workspace.files.compactMap { paths[$0] })
        }
    }

    // MARK: Files (the subset of XPDF's formats XCast needs)

    struct Library: Decodable {
        struct Entry: Decodable {
            struct ViewState: Decodable { var pageIndex: Int? }
            var id: UUID
            var path: String
            var viewState: ViewState?
            var lastOpened: Date
        }
        var entries: [Entry] = []
        var recents: [UUID] = []
    }

    struct Session: Decodable {
        struct Set: Decodable {
            struct Workspace: Decodable { var files: [UUID] }
            var id: UUID
            var name: String
            var workspace: Workspace
        }
        var studySets: [Set] = []
    }

    private func load() -> (Library, Session) {
        let libraryURL = directory.appending(path: "library.json")
        let sessionURL = directory.appending(path: "session.json")
        let stamp = [libraryURL, sessionURL].map {
            (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        }
        if let cache, cache.stamp == stamp { return (cache.library, cache.session) }
        let decoder = JSONDecoder()
        let library = (try? Data(contentsOf: libraryURL)).flatMap { try? decoder.decode(Library.self, from: $0) } ?? Library()
        let session = (try? Data(contentsOf: sessionURL)).flatMap { try? decoder.decode(Session.self, from: $0) } ?? Session()
        cache = (stamp, library, session)
        return (library, session)
    }
}
