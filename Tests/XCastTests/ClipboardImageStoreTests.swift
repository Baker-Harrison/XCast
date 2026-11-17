import AppKit
import XCTest
@testable import XCast

final class ClipboardImageStoreTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func tiffData(width: Int, height: Int) throws -> Data {
        let image = NSImage(size: NSSize(width: width, height: height))
        image.lockFocus()
        NSColor.red.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        image.unlockFocus()
        return try XCTUnwrap(image.tiffRepresentation)
    }

    func testStoresPNGWithSummaryAndDedupesIdenticalImages() throws {
        let store = ClipboardImageStore(directory: directory)
        let data = try tiffData(width: 4, height: 3)
        let first = try XCTUnwrap(store.store(imageData: data))
        let second = try XCTUnwrap(store.store(imageData: data))
        XCTAssertEqual(first, second)
        XCTAssertTrue(first.summary.hasPrefix("Image "))
        XCTAssertNotNil(store.image(named: first.fileName))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [first.fileName])
    }

    func testRejectsNonImageData() {
        XCTAssertNil(ClipboardImageStore(directory: directory).store(imageData: Data("nope".utf8)))
    }

    func testPruneRemovesOldUnreferencedFilesButKeepsReferencedAndFreshOnes() throws {
        let store = ClipboardImageStore(directory: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let old = Date().addingTimeInterval(-3600)
        for name in ["kept.png", "stale.png", "fresh.png"] {
            try Data([0]).write(to: store.url(for: name))
        }
        for name in ["kept.png", "stale.png"] {
            try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: store.url(for: name).path)
        }
        store.prune(keeping: ["kept.png"])
        let remaining = Set(try FileManager.default.contentsOfDirectory(atPath: directory.path))
        XCTAssertEqual(remaining, ["kept.png", "fresh.png"])
    }
}
