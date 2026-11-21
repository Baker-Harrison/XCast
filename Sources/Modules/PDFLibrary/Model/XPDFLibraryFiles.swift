import Foundation

struct XPDFLibraryFile: Decodable {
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

struct XPDFSessionFile: Decodable {
    struct StudySetEntry: Decodable {
        struct Workspace: Decodable { var files: [UUID] }
        var id: UUID
        var name: String
        var workspace: Workspace
    }
    var studySets: [StudySetEntry] = []
}

struct RecentPDF: Identifiable, Equatable {
    let id: UUID
    let path: String
    let page: Int?
    let lastOpened: Date
    var name: String { URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent }
    var folder: String { (URL(fileURLWithPath: path).deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath }
    var subtitle: String { page.map { "Page \($0 + 1) · \(folder)" } ?? folder }
}

struct StudySet: Identifiable, Equatable {
    let id: UUID
    let name: String
    let paths: [String]
    var documentNames: [String] { paths.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent } }
    var subtitle: String { "\(paths.count) PDF\(paths.count == 1 ? "" : "s") · " + documentNames.joined(separator: ", ") }
}

struct XPDFLibrarySnapshot {
    var library = XPDFLibraryFile()
    var session = XPDFSessionFile()

    var recents: [RecentPDF] {
        let byID = Dictionary(library.entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return library.recents.compactMap { byID[$0] }.map {
            RecentPDF(id: $0.id, path: $0.path, page: $0.viewState?.pageIndex, lastOpened: $0.lastOpened)
        }
    }

    var studySets: [StudySet] {
        let paths = Dictionary(library.entries.map { ($0.id, $0.path) }, uniquingKeysWith: { first, _ in first })
        return session.studySets.map { set in
            StudySet(id: set.id, name: set.name, paths: set.workspace.files.compactMap { paths[$0] })
        }
    }

    func matching(_ query: String, studySetLimit: Int = 2, recentLimit: Int = 3) -> (studySets: [StudySet], recents: [RecentPDF]) {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        return (Array(studySets.filter { $0.name.lowercased().contains(needle) }.prefix(studySetLimit)),
                Array(recents.filter { $0.name.lowercased().contains(needle) }.prefix(recentLimit)))
    }
}

struct PDFLibrarySettings: Codable, Equatable {
    var showInSearch = true
    var hasAccessed = false

    static let minimumQueryLength = 3

    func searches(_ query: String) -> Bool {
        showInSearch && hasAccessed && query.trimmingCharacters(in: .whitespaces).count >= Self.minimumQueryLength
    }
}
