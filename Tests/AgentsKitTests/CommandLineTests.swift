import Testing
@testable import AgentsKit

struct CommandLineTests {
    @Test func startsANewSessionThroughTheUnmodifiedBinaryInStreamingMode() {
        let line = AgentCommandLine(executable: "/usr/local/bin/claude", session: .start("abc"), options: .standard)
        let arguments = line.arguments
        #expect(arguments.starts(with: ["-p", "--input-format", "stream-json", "--output-format", "stream-json"]))
        #expect(arguments.contains("--include-partial-messages"))
        #expect(arguments.suffix(2) == ["--session-id", "abc"])
        #expect(Self.value(after: "--permission-prompt-tool", in: arguments) == "stdio")
        #expect(Self.value(after: "--permission-mode", in: arguments) == "auto")
        #expect(Self.value(after: "--model", in: arguments) == "opus")
    }

    @Test func neverPassesFlagsThatBypassSignInOrSafety() {
        for mode in AgentPermissionMode.allCases {
            let options = LaunchOptions(permissionMode: mode, ultracode: true, speed: .fast)
            let arguments = AgentCommandLine(executable: "claude", session: .resume("s"), options: options).arguments
            #expect(Set(arguments).isDisjoint(with: AgentCommandLine.forbiddenFlags))
        }
    }

    @Test func resumesAnExistingSession() {
        let arguments = AgentCommandLine(executable: "claude", session: .resume("s1"), options: .standard).arguments
        #expect(arguments.suffix(2) == ["--resume", "s1"])
        #expect(!arguments.contains("--session-id"))
    }

    @Test func effortUltracodeAndFastTravelAsFlagSettings() {
        let options = LaunchOptions(model: "fable", effort: .xhigh, ultracode: true, speed: .fast)
        let arguments = AgentCommandLine(executable: "claude", session: .start("s"), options: options).arguments
        let settings = Self.value(after: "--settings", in: arguments).flatMap(JSONValue.parse)
        #expect(settings?["effortLevel"]?.string == "xhigh")
        #expect(settings?["ultracode"]?.bool == true)
        #expect(settings?["fastMode"]?.bool == true)
        #expect(Self.value(after: "--model", in: arguments) == "fable")
    }

    @Test func standardOptionsLeaveUltracodeAndFastModeOff() {
        let settings = LaunchOptions.standard.flagSettings
        #expect(settings["ultracode"] == nil)
        #expect(settings["fastMode"] == nil)
    }

    @Test func onlySessionLevelSettingsNeedARestart() {
        let running = LaunchOptions.standard
        var changed = running
        changed.model = "haiku"
        changed.permissionMode = .bypassPermissions
        #expect(!changed.needsRestart(comparedTo: running))
        changed.ultracode = true
        #expect(changed.needsRestart(comparedTo: running))
    }

    @Test func userMessagesAndPermissionAnswersMatchTheStreamingProtocol() {
        let message = AgentMessage.user("hello")
        #expect(message["type"]?.string == "user")
        #expect(message["message"]?["content"]?.string == "hello")
        let allow = AgentMessage.allow("r1", input: .object(["command": .string("ls")]))
        #expect(allow["response"]?["request_id"]?.string == "r1")
        #expect(allow["response"]?["response"]?["behavior"]?.string == "allow")
        #expect(allow["response"]?["response"]?["updatedInput"]?["command"]?.string == "ls")
        let deny = AgentMessage.deny("r2", message: "no")
        #expect(deny["response"]?["response"]?["behavior"]?.string == "deny")
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }
}
