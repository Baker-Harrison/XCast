import XCastCore
import Foundation

enum FocusStorage {
    static let sessionsFileName = "sessions.json"

    static let store: JSONFileStore = {
        let support = JSONFileStore.applicationSupport
        let focus = JSONFileStore(directory: support.directory.appendingPathComponent("Focus Timer", isDirectory: true))
        try? FileManager.default.createDirectory(at: focus.directory, withIntermediateDirectories: true)
        let legacy = support.directory.deletingLastPathComponent()
            .appendingPathComponent("Tomato2", isDirectory: true)
            .appendingPathComponent(sessionsFileName)
        let target = focus.url(for: sessionsFileName)
        if !FileManager.default.fileExists(atPath: target.path), FileManager.default.fileExists(atPath: legacy.path) {
            try? FileManager.default.copyItem(at: legacy, to: target)
        }
        return focus
    }()

    static var directory: URL { store.directory }
}
