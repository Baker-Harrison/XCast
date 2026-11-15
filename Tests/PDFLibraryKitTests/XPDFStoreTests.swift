import XCTest
@testable import PDFLibraryKit

@MainActor
final class XPDFStoreTests: XCTestCase {
    func testReadsRecentsAndStudySets() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "xpdf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = UUID(), b = UUID()
        let library = """
        {"entries":[{"id":"\(a)","path":"/x/Textbook.pdf","bookmark":"AA==","lastOpened":800000000,"viewState":{"pageIndex":6}},
                    {"id":"\(b)","path":"/x/Notes.pdf","bookmark":"AA==","lastOpened":800000001}],
         "recents":["\(b)","\(a)"]}
        """
        let session = """
        {"open":[],"studySets":[{"id":"\(UUID())","name":"Exam 2","workspace":{"linkScroll":false,"files":["\(a)","\(b)"]}}]}
        """
        try library.write(to: dir.appending(path: "library.json"), atomically: true, encoding: .utf8)
        try session.write(to: dir.appending(path: "session.json"), atomically: true, encoding: .utf8)

        let store = XPDFStore(directory: dir)
        XCTAssertEqual(store.recents().map(\.name), ["Notes", "Textbook"])
        XCTAssertEqual(store.recents().last?.page, 6)
        XCTAssertEqual(store.studySets().first?.name, "Exam 2")
        XCTAssertEqual(store.studySets().first?.paths, ["/x/Textbook.pdf", "/x/Notes.pdf"])
    }

    func testMissingFilesGiveEmptyResults() {
        let store = XPDFStore(directory: URL(fileURLWithPath: "/nonexistent-\(UUID())"))
        XCTAssertTrue(store.recents().isEmpty)
        XCTAssertTrue(store.studySets().isEmpty)
    }
}
