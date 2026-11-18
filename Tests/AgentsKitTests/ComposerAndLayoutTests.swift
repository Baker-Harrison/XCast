import Foundation
import Testing
@testable import AgentsKit

struct ComposerAndLayoutTests {
    @Test func slashTriggersOnlyAtTheStartOfTheMessage() {
        #expect(ComposerTrigger.detect(in: "/rev", cursor: 4) == ComposerTrigger(kind: .command, query: "rev", range: NSRange(location: 0, length: 4)))
        #expect(ComposerTrigger.detect(in: "  /co", cursor: 5)?.kind == .command)
        #expect(ComposerTrigger.detect(in: "fix a/b", cursor: 7) == nil)
        #expect(ComposerTrigger.detect(in: "look at /tmp", cursor: 12) == nil)
    }

    @Test func atTriggersFileMentionsAnywhere() {
        let trigger = ComposerTrigger.detect(in: "check @Capt and", cursor: 11)
        #expect(trigger == ComposerTrigger(kind: .file, query: "Capt", range: NSRange(location: 6, length: 5)))
        let applied = trigger?.applying("@Sources/Capture.swift ", to: "check @Capt and")
        #expect(applied?.text == "check @Sources/Capture.swift  and")
        #expect(applied?.cursor == 29)
        #expect(ComposerTrigger.detect(in: "hello ", cursor: 6) == nil)
    }

    @Test func commandsComeFromTheCLIAndRankByName() {
        let response: JSONValue = .object(["commands": .array([
            .object(["name": .string("compact"), "description": .string("Free up context"), "argumentHint": .string("<instructions>")]),
            .object(["name": .string("full-stop"), "description": .string("Build end to end (user)")]),
            .object(["name": .string("mattpocock-skills:code-review"), "description": .string("(mattpocock-skills) Review changes")]),
            .object(["name": .string("__remote-workflow"), "description": .string("internal")]),
            .object(["name": .string("agents"), "description": .string("(removed) Ask Claude")]),
        ])])
        let commands = SlashCommand.decode(initializeResponse: response)
        #expect(commands.map(\.name) == ["compact", "full-stop", "mattpocock-skills:code-review"])
        #expect(commands[1].isSkill && commands[1].cleanSummary == "Build end to end")
        #expect(commands[2].cleanSummary == "Review changes")
        #expect(SlashCommand.matching("code", in: commands).first?.name == "mattpocock-skills:code-review")
        #expect(SlashCommand.matching("co", in: commands).first?.name == "compact")
    }

    @Test func fileMentionsPreferFileNameMatches() {
        let paths = ["Sources/XCastKit/CaptureChrome.swift", "Tests/CaptureKitTests/CaptureGridTests.swift", "README"]
        #expect(FileMentions.rank("chrome", in: paths).first == "Sources/XCastKit/CaptureChrome.swift")
        #expect(FileMentions.mention("a b/c.txt") == "@\"a b/c.txt\"")
    }

    @Test func attachmentsTravelAsImagesAndFileMentions() {
        #expect(AgentAttachment.forFile("/tmp/shot.PNG").kind == .image)
        #expect(AgentAttachment.forFile("/tmp/notes.md").kind == .file)
        let prompt = AgentAttachment.prompt("Review this", attaching: [.forFile("/tmp/notes.md"), .forFile("/tmp/shot.png")])
        #expect(prompt == "Review this\n\n@/tmp/notes.md")
        let message = AgentMessage.user("What is this?", images: [EncodedImage(mediaType: "image/png", base64: "AAAA")])
        let blocks = message["message"]?["content"]?.array
        #expect(blocks?.first?["type"]?.string == "image")
        #expect(blocks?.first?["source"]?["media_type"]?.string == "image/png")
        #expect(blocks?.last?["text"]?.string == "What is this?")
    }

    @Test func toolCallsCollapseIntoOneStepsBlockBetweenMessages() {
        var transcript = Transcript()
        let date = Date()
        transcript.appendUser("Fix it", at: date)
        transcript.apply(.assistantText(messageID: "a", text: "Looking."), at: date)
        transcript.apply(.toolCall(id: "1", name: "Read", input: .object(["file_path": .string("/x/A.swift")])), at: date)
        transcript.apply(.toolCall(id: "2", name: "Edit", input: .object(["file_path": .string("/x/A.swift")])), at: date)
        transcript.apply(.toolCall(id: "3", name: "Bash", input: .object(["command": .string("swift test")])), at: date)
        transcript.apply(.permission(PermissionRequest(requestID: "r", toolName: "Bash", displayName: "Bash", input: .null,
                                                       summary: "rm", suggestions: nil, toolUseID: nil)), at: date)
        transcript.apply(.assistantText(messageID: "b", text: "Done."), at: date)
        transcript.apply(.turnFinished(TurnOutcome(isError: false, text: "", costUSD: 0, durationSeconds: 1)), at: date)
        let blocks = TranscriptLayout.blocks(transcript.entries)
        #expect(blocks.map { block -> String in
            switch block {
            case .user: "user"
            case .assistant: "assistant"
            case .steps(_, let items): "steps\(items.count)"
            case .notice: "notice"
            }
        } == ["user", "assistant", "steps3", "assistant"])
        guard case .steps(_, let items) = blocks[2] else { return }
        #expect(TranscriptLayout.summary(of: items) == "Edited A.swift, ran 1 command, explored 1 file")
    }

    @Test func failedTurnsBecomeErrorNotices() {
        var transcript = Transcript()
        transcript.apply(.turnFinished(TurnOutcome(isError: true, text: "Rate limited", costUSD: 0, durationSeconds: 0)), at: Date())
        #expect(TranscriptLayout.blocks(transcript.entries) == [.notice(id: "entry:1", text: "Rate limited", isError: true)])
    }
}
