import Foundation
import Testing
@testable import AgentsKit

struct TranscriptTests {
    static func fixture(_ name: String) throws -> String {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    static func replay(_ lines: [String]) -> Transcript {
        var transcript = Transcript()
        let date = Date(timeIntervalSince1970: 0)
        for line in lines {
            for event in AgentEvent.decode(line) { transcript.apply(event, at: date) }
        }
        return transcript
    }

    @Test func recordedTurnBecomesToolCardsAndAFinalReply() throws {
        let text = try Self.fixture("write-and-bash-turn.jsonl")
        let transcript = Self.replay(text.split(separator: "\n").map(String.init))
        #expect(transcript.sessionID == "11111111-2222-3333-4444-555555555555")
        let tools = transcript.entries.compactMap { entry -> ToolEntry? in
            if case .tool(let tool) = entry.kind { return tool }
            return nil
        }
        #expect(tools.map(\.name) == ["Write", "Bash"])
        #expect(tools.filter { !$0.isFinished }.isEmpty)
        #expect(tools[1].result == "hello.txt")
        #expect(transcript.touchedFiles == ["/tmp/demo/hello.txt"])
        #expect(transcript.lastOutcome?.isError == false)
        #expect(transcript.lastAssistantText?.isEmpty == false)
        #expect(!transcript.entries.contains { entry in
            if case .assistant(_, _, true) = entry.kind { return true }
            return false
        })
    }

    @Test func streamedTextIsReplacedByTheFinalMessage() {
        var transcript = Transcript()
        let date = Date()
        transcript.apply(.assistantDelta(messageID: "m", text: "Hel"), at: date)
        transcript.apply(.assistantDelta(messageID: "m", text: "lo"), at: date)
        #expect(transcript.activityLine == "Writing…")
        transcript.apply(.assistantText(messageID: "m", text: "Hello!"), at: date)
        #expect(transcript.assistantTexts == ["Hello!"])
    }

    @Test func permissionRequestsWaitUntilResolved() {
        let line = #"{"type":"control_request","request_id":"r9","request":{"subtype":"can_use_tool","tool_name":"Bash","display_name":"Bash","input":{"command":"rm -rf build"},"permission_suggestions":[],"tool_use_id":"t1"}}"#
        var transcript = Transcript()
        for event in AgentEvent.decode(line) { transcript.apply(event, at: Date()) }
        #expect(transcript.pendingPermissions.first?.summary == "rm -rf build")
        #expect(transcript.activityLine == "Waiting for you")
        transcript.resolve("r9", as: .denied)
        #expect(transcript.pendingPermissions.isEmpty)
    }

    @Test func subagentEventsCountAsStepsOnTheirParentTool() {
        var transcript = Transcript()
        transcript.apply(.toolCall(id: "task", name: "Task", input: .object(["description": .string("Explore")])), at: Date())
        let nested = #"{"type":"assistant","parent_tool_use_id":"task","message":{"id":"x","content":[{"type":"text","text":"hi"}]}}"#
        for event in AgentEvent.decode(nested) { transcript.apply(event, at: Date()) }
        guard case .tool(let tool) = transcript.entries.last?.kind else { Issue.record("missing tool"); return }
        #expect(tool.subagentSteps == 1)
        #expect(transcript.assistantTexts.isEmpty)
    }

    @Test func failedTurnsCarryTheirErrorText() {
        let line = #"{"type":"result","subtype":"error_during_execution","is_error":true,"errors":["Not logged in"],"total_cost_usd":0}"#
        #expect(AgentEvent.decode(line) == [.turnFinished(TurnOutcome(isError: true, text: "Not logged in", costUSD: 0, durationSeconds: 0))])
    }

    @Test func modelListComesFromTheCLI() throws {
        let json = try #require(JSONValue.parse(Self.fixture("list-models.json")))
        let response = try #require(json["response"]?["response"])
        let catalog = try #require(AgentModelCatalog.decode(listModelsResponse: response))
        #expect(catalog.featured.map(\.displayName) == ["Opus 5.5", "Sonnet 5.5", "Fable 5.2", "Haiku 5.5"])
        #expect(!catalog.models.contains { $0.value == "default" })
        #expect(catalog.others.contains { $0.value == "claude-opus-4-8" })
        #expect(catalog.model(for: "opus").efforts == ReasoningEffort.allCases)
        #expect(catalog.matching("son").map(\.value).contains("sonnet"))
    }

    @Test func questionsAreParsedAndAnsweredInPlace() {
        let input: JSONValue = .object(["questions": .array([.object([
            "question": .string("Which database?"), "header": .string("DB"), "multiSelect": .bool(false),
            "options": .array([.object(["label": .string("Postgres"), "description": .string("Relational")]),
                               .object(["label": .string("SQLite")])]),
        ])])])
        let questions = AgentQuestion.parse(input)
        #expect(questions.first?.options.map(\.label) == ["Postgres", "SQLite"])
        let answered = AgentQuestion.answering(input, with: ["Which database?": "SQLite"])
        #expect(answered["answers"]?["Which database?"]?.string == "SQLite")
        #expect(answered["questions"] == input["questions"])
    }

    @Test func titlesComeFromTheFirstLineOfThePrompt() {
        #expect(AgentTitle.from(prompt: "  Fix the   crash\nmore detail") == "Fix the crash")
        let long = AgentTitle.from(prompt: String(repeating: "word ", count: 40))
        #expect(long.count <= AgentTitle.maximumLength + 1)
        #expect(long.hasSuffix("…"))
        #expect(AgentTitle.cleaned(generated: "\"Fix Capture Border\"\n") == "Fix Capture Border")
    }

    @Test func streamingDeltasAreNotWrittenToTheThreadLog() {
        #expect(!AgentLogRecord.persistable(#"{"type":"stream_event","event":{}}"#))
        #expect(AgentLogRecord.persistable(#"{"type":"assistant","message":{}}"#))
    }
}
