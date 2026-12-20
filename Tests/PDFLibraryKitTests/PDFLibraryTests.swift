import Foundation
import Testing
import XCastKit
@testable import PDFLibraryKit

@MainActor
struct PDFLibraryTests {
    private let directory: URL
    private let textbook = UUID()
    private let notes = UUID()

    init() throws {
        directory = FileManager.default.temporaryDirectory.appending(path: "xpdf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = """
        {"entries":[{"id":"\(textbook)","path":"/x/Textbook.pdf","bookmark":"AA==","lastOpened":800000000,"viewState":{"pageIndex":6}},
                    {"id":"\(notes)","path":"/x/Notes.pdf","bookmark":"AA==","lastOpened":800000001}],
         "recents":["\(notes)","\(textbook)"]}
        """
        let session = """
        {"open":[],"studySets":[{"id":"\(UUID())","name":"Exam 2","workspace":{"linkScroll":false,"files":["\(textbook)","\(notes)"]}}]}
        """
        try library.write(to: directory.appending(path: "library.json"), atomically: true, encoding: .utf8)
        try session.write(to: directory.appending(path: "session.json"), atomically: true, encoding: .utf8)
    }

    private final class OpenedFiles { var batches: [[URL]] = [] }

    private func module(installed: Bool = true, existing: Set<String> = ["/x/Textbook.pdf", "/x/Notes.pdf"],
                        opened: OpenedFiles = OpenedFiles(), context: ModuleContext = .sandboxed("pdfs")) -> PDFLibraryModule {
        let app = XPDFApplication(locate: { installed ? URL(fileURLWithPath: "/Applications/XPDF.app") : nil },
                                  open: { files, _ in opened.batches.append(files) },
                                  fileExists: { existing.contains($0) })
        return PDFLibraryModule(context: context, store: XPDFStore(directory: directory), app: app)
    }

    @Test func readsRecentsInRecencyOrderWithTheirLastPage() async {
        let store = XPDFStore(directory: directory)
        await store.refreshSearch()?.value
        #expect(store.cachedSnapshot.recents.map(\.name) == ["Notes", "Textbook"])
        #expect(store.cachedSnapshot.recents.last?.page == 6)
        #expect(store.cachedSnapshot.recents.last?.subtitle == "Page 7 · /x")
    }

    @Test func resolvesStudySetFilesToPaths() async {
        let store = XPDFStore(directory: directory)
        await store.refreshSearch()?.value
        let set = store.cachedSnapshot.studySets.first
        #expect(set?.name == "Exam 2")
        #expect(set?.paths == ["/x/Textbook.pdf", "/x/Notes.pdf"])
        #expect(set?.subtitle == "2 PDFs · Textbook, Notes")
    }

    @Test func missingLibraryFilesGiveEmptyResults() async {
        let store = XPDFStore(directory: URL(fileURLWithPath: "/nonexistent-\(UUID())"))
        await store.refreshSearch()?.value
        #expect(store.cachedSnapshot.recents.isEmpty)
        #expect(store.cachedSnapshot.studySets.isEmpty)
    }

    @Test func offersNothingWhenXPDFIsNotInstalled() {
        let module = module(installed: false)
        #expect(module.commands().isEmpty)
        #expect(module.menuItems().isEmpty)
        #expect(module.open(["/x/Notes.pdf"]) == "XPDF isn't installed")
    }

    @Test func mainSearchStaysQuietUntilTheLibraryHasBeenOpened() async {
        let module = module()
        #expect(module.results(for: "notes").isEmpty)
        module.markAccessed()
        await module.store.refreshSearch()?.value
        #expect(module.results(for: "notes").map(\.title) == ["Notes"])
        #expect(module.results(for: "no").isEmpty)
    }

    @Test func searchKeepsTheLastSnapshotWhileRefreshing() async throws {
        let store = XPDFStore(directory: directory)
        await store.refreshSearch()?.value
        #expect(store.searchSnapshot(onChange: {}).recents.map(\.name) == ["Notes", "Textbook"])
        let library = directory.appending(path: "library.json")
        try FileManager.default.removeItem(at: library)
        store.stopRefreshing()

        var didChange = false
        #expect(store.searchSnapshot(onChange: { didChange = true }).recents.count == 2)
        await store.refreshSearch()?.value
        #expect(didChange)
        #expect(store.searchSnapshot(onChange: {}).recents.isEmpty)
    }

    @Test func mainSearchCanBeTurnedOff() {
        let module = module()
        module.markAccessed()
        module.settings.update { $0.showInSearch = false }
        #expect(module.results(for: "exam").isEmpty)
    }

    @Test func studySetsRankAheadOfSingleDocuments() async {
        let module = module()
        module.markAccessed()
        #expect(module.results(for: "e").isEmpty)
        await module.store.refreshSearch()?.value
        #expect(module.results(for: "exam").map(\.title) == ["Exam 2"])
    }

    @Test func openingTheRecentListRemembersAccess() async throws {
        let module = module()
        guard case .list(_, _, let provider)? = module.commands().first?.action else {
            Issue.record("Recent PDFs should open a list")
            return
        }
        #expect(provider().isEmpty)
        await module.store.refreshSearch()?.value
        #expect(provider().map(\.title) == ["Notes", "Textbook"])
        #expect(module.settings.value.hasAccessed)
    }

    @Test func opensOnlyFilesThatStillExist() {
        let opened = OpenedFiles()
        let module = module(existing: ["/x/Notes.pdf"], opened: opened)
        #expect(module.open(["/x/Textbook.pdf", "/x/Notes.pdf"]) == nil)
        #expect(opened.batches == [[URL(fileURLWithPath: "/x/Notes.pdf")]])
        #expect(module.open(["/x/Gone.pdf"]) == "The PDF has moved or been deleted")
    }

    @Test func settingsSurviveARelaunch() {
        let context = ModuleContext.sandboxed("pdfs-relaunch")
        module(context: context).markAccessed()
        #expect(module(context: context).settings.value.hasAccessed)
    }

    @Test func perKeySettingsFromEarlierVersionsAreCarriedOver() {
        let context = ModuleContext.sandboxed("pdfs-migration")
        context.preferences.set(false, forKey: "pdfs.showInSearch")
        context.preferences.set(true, forKey: "pdfs.accessed")
        #expect(module(context: context).settings.value == PDFLibrarySettings(showInSearch: false, hasAccessed: true))
    }
}
