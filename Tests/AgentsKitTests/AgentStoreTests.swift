import Foundation
import Testing
import XCastCore
import XCastKit
@testable import AgentsKit

@MainActor
struct AgentStoreTests {
    let directory: URL
    let preferences: AgentPreferences

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("agents-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let script = try #require(Bundle.module.url(forResource: "fake-claude", withExtension: "sh", subdirectory: "Fixtures"))
        let executable = directory.appendingPathComponent("claude")
        try FileManager.default.copyItem(at: script, to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        preferences = AgentPreferences(store: .isolated(named: "agents-tests-\(UUID().uuidString)"))
        preferences.claudePath = executable.path
        preferences.notifies = false
    }

    func makeStore() -> AgentStore {
        AgentStore(files: JSONFileStore(directory: directory), preferences: preferences)
    }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    @Test func aThreadRunsThroughTheCLIAndIsReadyForReview() async throws {
        let store = makeStore()
        let thread = store.startThread(in: directory.path, prompt: "Say hello", options: .standard)
        await waitUntil { store.thread(thread.id)?.finishedAt != nil }
        let finished = try #require(store.thread(thread.id))
        #expect(finished.state == .idle)
        #expect(finished.hasLaunched)
        #expect(finished.sessionID == "fake-session")
        #expect(finished.lastMessage == "Hello from fake claude")
        #expect(store.session(for: thread.id)?.transcript.lastAssistantText == "Hello from fake claude")
        store.updateThread(thread.id) { $0.lastViewedAt = .distantPast }
        #expect(store.ordered().first?.0 == .review)
        store.shutdown()
    }

    @Test func permissionRequestsWaitForAnAnswerThenContinue() async throws {
        let store = makeStore()
        let thread = store.startThread(in: directory.path, prompt: "please ask-permission", options: .standard)
        await waitUntil { store.thread(thread.id)?.state == .waitingForYou }
        #expect(store.ordered().first?.0 == .needsYou)
        let session = try #require(store.session(for: thread.id))
        let request = try #require(session.transcript.pendingPermissions.first)
        #expect(request.summary == "make")
        session.answer(request, with: .allow)
        await waitUntil { store.thread(thread.id)?.lastMessage == "done after permission" }
        #expect(store.thread(thread.id)?.state == .idle)
        #expect(session.transcript.pendingPermissions.isEmpty)
        store.shutdown()
    }

    @Test func historySurvivesARelaunchAndRunningThreadsBecomeInterrupted() async throws {
        let store = makeStore()
        let thread = store.startThread(in: directory.path, prompt: "Say hello", options: .standard)
        await waitUntil { store.thread(thread.id)?.finishedAt != nil }
        store.updateThread(thread.id) { $0.state = .running }
        store.shutdown()

        let reopened = makeStore()
        #expect(reopened.thread(thread.id)?.state == .interrupted)
        let transcript = try #require(reopened.session(for: thread.id)?.transcript)
        #expect(transcript.userMessages == ["Say hello"])
        #expect(transcript.lastAssistantText == "Hello from fake claude")
        #expect(reopened.search("hello").first?.id == thread.id)
    }

    @Test func aMissingCLIIsReportedInsteadOfCrashing() throws {
        let store = AgentStore(files: JSONFileStore(directory: directory), preferences: preferences, locateClaude: { _ in nil })
        let thread = store.startThread(in: directory.path, prompt: "hi", options: .standard)
        #expect(store.thread(thread.id)?.state == .failed)
        let notice = store.session(for: thread.id)?.transcript.entries.last
        guard case .notice(let text, true) = notice?.kind else { Issue.record("expected an error notice"); return }
        #expect(text.contains("isn't installed"))
    }

    @Test func deletingAThreadRemovesItsHistory() async throws {
        let store = makeStore()
        let thread = store.startThread(in: directory.path, prompt: "Say hello", options: .standard)
        await waitUntil { store.thread(thread.id)?.finishedAt != nil }
        store.delete(thread.id)
        #expect(store.thread(thread.id) == nil)
        let log = directory.appendingPathComponent("Agents/\(thread.id).jsonl")
        #expect(!FileManager.default.fileExists(atPath: log.path))
    }
}
