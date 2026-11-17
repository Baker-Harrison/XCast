import XCTest
@testable import XCastCore

@MainActor
final class ClipboardFastPathTests: XCTestCase {
    func testVisibleContentMatchesTrimming() {
        for s in ["", " ", "\n\t ", "\u{00A0}", "\u{2028}", "a", "  a  ", "\u{200B}", "é", " \n x"] {
            XCTAssertEqual(ClipboardHistory.hasVisibleContent(s), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, s.debugDescription)
        }
    }

    func testLimitMatchesCount() {
        let max = ClipboardHistory.maxTextLength
        for s in [String(repeating: "a", count: max), String(repeating: "a", count: max + 1),
                  String(repeating: "é", count: max), String(repeating: "é", count: max + 1),
                  String(repeating: "👨‍👩‍👧", count: max / 4), "short"] {
            XCTAssertEqual(ClipboardHistory.fitsLimit(s), s.count <= max)
        }
    }
}

@MainActor
final class BackgroundSaveTests: XCTestCase {
    func testCoalescedBackgroundSaveWritesLatestValue() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = JSONFileStore(directory: dir)
        for i in 0..<50 { store.saveInBackground([i], to: "x.json") }
        JSONFileStore.flushPendingWrites()
        XCTAssertEqual(store.load([Int].self, from: "x.json"), [49])
    }
}

final class CorruptFileQuarantineTests: XCTestCase {
    private struct Payload: Codable, Equatable { var value: Int }

    func testUnreadableFileIsMovedAsideInsteadOfLeftToBeOverwritten() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = JSONFileStore(directory: dir)
        try Data("{not json".utf8).write(to: store.url(for: "data.json"))

        XCTAssertNil(store.load(Payload.self, from: "data.json"))

        XCTAssertFalse(FileManager.default.fileExists(atPath: store.url(for: "data.json").path))
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        let backup = try XCTUnwrap(names.first { $0.hasPrefix("data.json.corrupt-") })
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent(backup), encoding: .utf8), "{not json")
    }

    func testMissingFileIsNotQuarantined() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = JSONFileStore(directory: dir)
        XCTAssertNil(store.load(Payload.self, from: "absent.json"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path))
    }

    func testValidFileLoadsAndStays() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = JSONFileStore(directory: dir)
        XCTAssertTrue(store.save(Payload(value: 7), to: "ok.json"))
        XCTAssertEqual(store.load(Payload.self, from: "ok.json"), Payload(value: 7))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["ok.json"])
    }
}
