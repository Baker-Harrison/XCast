import Foundation
import XCastCore

struct FocusStorage {
    static let sessionsFileName = "sessions.json"
    static let folderName = "Focus Timer"

    let files: JSONFileStore
    let blocker: WebsiteBlocker

    init(supportDirectory: URL) {
        files = JSONFileStore(directory: supportDirectory.appendingPathComponent(Self.folderName, isDirectory: true))
        blocker = WebsiteBlocker(directory: files.directory)
        try? FileManager.default.createDirectory(at: files.directory, withIntermediateDirectories: true)
        let legacy = supportDirectory.deletingLastPathComponent()
            .appendingPathComponent("Tomato2", isDirectory: true)
            .appendingPathComponent(Self.sessionsFileName)
        let target = files.url(for: Self.sessionsFileName)
        if !FileManager.default.fileExists(atPath: target.path), FileManager.default.fileExists(atPath: legacy.path) {
            try? FileManager.default.copyItem(at: legacy, to: target)
        }
    }

    func loadSessions() -> [Session] { files.load([Session].self, from: Self.sessionsFileName) ?? [] }
    func saveSessions(_ sessions: [Session]) { files.saveInBackground(sessions, to: Self.sessionsFileName) }
    func flush() { files.flushPendingWrites() }
}
