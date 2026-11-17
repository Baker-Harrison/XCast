import XCTest
@testable import CaptureKit

@MainActor
final class HistoryCorruptIndexTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        setenv("XCAST_CAPTURE_HISTORY_DIR", directory.path, 1)
    }

    override func tearDown() async throws {
        unsetenv("XCAST_CAPTURE_HISTORY_DIR")
        try? FileManager.default.removeItem(at: directory)
    }

    func testUnreadableIndexIsQuarantinedInsteadOfOverwritten() throws {
        let index = directory.appendingPathComponent("index.json")
        try Data("{broken".utf8).write(to: index)

        let history = History()

        XCTAssertTrue(history.items.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: index.path))
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        let backup = try XCTUnwrap(names.first { $0.hasPrefix("index.json.corrupt-") })
        XCTAssertEqual(try String(contentsOf: directory.appendingPathComponent(backup), encoding: .utf8), "{broken")
    }

    func testMissingIndexStartsEmptyWithoutQuarantine() throws {
        let history = History()
        XCTAssertTrue(history.items.isEmpty)
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertFalse(names.contains { $0.contains("corrupt") })
    }
}
