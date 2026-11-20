import Foundation
import Testing
import XCastCore
import XCastKit
@testable import AgentsKit

@MainActor
struct AgentStoreTests {
    let directory: URL
    let preferences: AgentPreferences
    let host = TestAgentHost()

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
        AgentStore(files: JSONFileStore(directory: directory), preferences: preferences, hostEndpoint: host.endpoint)
    }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    func waitUntilHostHoldsNoSessions() async {
        for _ in 0..<200 {
            let probe = makeStore()
            let live = await probe.host.connect()
            probe.host.disconnect()
            if live == [] { return }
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
        await waitUntilHostHoldsNoSessions()

        let reopened = makeStore()
        await reopened.resumeLiveThreads()
        #expect(reopened.thread(thread.id)?.state == .interrupted)
        let transcript = try #require(reopened.session(for: thread.id)?.transcript)
        #expect(transcript.userMessages == ["Say hello"])
        #expect(transcript.lastAssistantText == "Hello from fake claude")
        #expect(reopened.search("hello").first?.id == thread.id)
    }

    @Test func aThreadWaitingForPermissionSurvivesTheAppRestarting() async throws {
        let first = makeStore()
        let thread = first.startThread(in: directory.path, prompt: "please ask-permission", options: .standard)
        await waitUntil { first.thread(thread.id)?.state == .waitingForYou }
        first.shutdown()

        let second = makeStore()
        await second.resumeLiveThreads()
        #expect(second.thread(thread.id)?.state == .waitingForYou)
        let session = try #require(second.session(for: thread.id))
        #expect(session.isProcessAlive)
        let request = try #require(session.transcript.pendingPermissions.first)
        #expect(request.summary == "make")
        session.answer(request, with: .allow)
        await waitUntil { second.thread(thread.id)?.lastMessage == "done after permission" }
        #expect(second.thread(thread.id)?.state == .idle)
        #expect(session.transcript.pendingPermissions.isEmpty)
        second.shutdown()
    }

    @Test func aTurnThatFinishedWhileTheAppWasAwayIsPickedUpOnRelaunch() async throws {
        let first = makeStore()
        let thread = first.startThread(in: directory.path, prompt: "please ask-permission", options: .standard)
        await waitUntil { first.thread(thread.id)?.state == .waitingForYou }
        let request = try #require(first.session(for: thread.id)?.transcript.pendingPermissions.first)
        first.session(for: thread.id)?.answer(request, with: .allow)
        first.shutdown()

        let second = makeStore()
        await second.resumeLiveThreads()
        await waitUntil { second.thread(thread.id)?.lastMessage == "done after permission" }
        #expect(second.thread(thread.id)?.state == .idle)
        #expect(second.session(for: thread.id)?.isTurnActive == false)
        let texts = second.session(for: thread.id)?.transcript.entries.count ?? 0
        let third = makeStore()
        await third.resumeLiveThreads()
        #expect(third.session(for: thread.id)?.transcript.entries.count == texts)
        second.shutdown()
        third.shutdown()
    }

    @Test func idleProcessesAreStoppedWhenTheAppQuits() async throws {
        let first = makeStore()
        let thread = first.startThread(in: directory.path, prompt: "Say hello", options: .standard)
        await waitUntil { first.thread(thread.id)?.finishedAt != nil }
        first.shutdown()
        await waitUntilHostHoldsNoSessions()

        let second = makeStore()
        let live = await second.host.connect()
        #expect(live == [])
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
