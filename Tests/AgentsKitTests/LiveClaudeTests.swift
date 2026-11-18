import Foundation
import Testing
import XCastCore
import XCastKit
@testable import AgentsKit

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["XCAST_LIVE_CLAUDE"] == "1"), .serialized)
struct LiveClaudeTests {
    func waitUntil(seconds: Double = 90, _ condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition(), Date() < deadline { try? await Task.sleep(for: .milliseconds(100)) }
    }

    @Test func commandsAndSkillsComeFromTheInstalledCLIWithoutAPrompt() async throws {
        let executable = try #require(ClaudeCLI.locate(override: ""))
        let commands = await ClaudeCLI.fetchCommands(executable, in: NSTemporaryDirectory())
        #expect(commands.contains { $0.name == "compact" })
        #expect(!commands.filter { $0.isSkill }.isEmpty)
    }

    @Test func realClaudeCodeAsksPermissionWritesAFileAndResumes() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("xcast-live-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let preferences = AgentPreferences(store: .isolated(named: "agents-live-\(UUID().uuidString)"))
        preferences.notifies = false
        let store = AgentStore(files: JSONFileStore(directory: folder.appendingPathComponent("support")), preferences: preferences)
        let options = LaunchOptions(model: "haiku", effort: .low, permissionMode: .manual, ultracode: true)
        let thread = store.startThread(in: folder.path, prompt: "Use the Write tool to create note.txt containing the word pineapple. Then reply with just: written",
                                       options: options)
        await waitUntil { store.thread(thread.id)?.state == .waitingForYou }
        let session = try #require(store.session(for: thread.id))
        let request = try #require(session.transcript.pendingPermissions.first)
        #expect(request.toolName == "Write")
        session.answer(request, with: .allow)
        await waitUntil { store.thread(thread.id)?.finishedAt != nil && store.thread(thread.id)?.state != .running }
        let contents = try String(contentsOf: folder.appendingPathComponent("note.txt"), encoding: .utf8)
        #expect(contents.contains("pineapple"))
        #expect(store.thread(thread.id)?.hasLaunched == true)
        #expect(!session.ultracodeUnavailable)
        #expect(store.catalog.models.contains { $0.value == "claude-opus-4-8" })

        session.stop()
        await waitUntil(seconds: 10) { !session.isProcessAlive }
        let firstFinish = store.thread(thread.id)?.finishedAt
        session.send("What word did you write to the file? Reply with the word only.")
        await waitUntil { store.thread(thread.id)?.finishedAt != firstFinish && store.thread(thread.id)?.state != .running }
        #expect(session.transcript.lastAssistantText?.lowercased().contains("pineapple") == true)
        #expect(store.search("pineapple").first?.id == thread.id)
        store.delete(thread.id)
        store.shutdown()
    }
}
