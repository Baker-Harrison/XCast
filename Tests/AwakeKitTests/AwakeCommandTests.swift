import Foundation
import Testing
import XCastKit
@testable import AwakeKit

@MainActor
struct AwakeCommandTests {
    let fake = FakeAwakeSystem()

    private func parse(_ text: String) -> TimeInterval? { AwakeDurationQuery.seconds(in: text) }

    @Test func understandsDurationsWithUnits() {
        #expect(parse("awake 2h") == 7200)
        #expect(parse("awake 90") == 5400)
        #expect(parse("awake 45 min") == 2700)
        #expect(parse("caffeinate 30s") == 30)
        #expect(parse("Keep Awake for 1.5 hours") == 5400)
        #expect(parse("coffee 10m") == 600)
    }

    @Test func rejectsQueriesThatAreNotDurations() {
        for text in ["awake", "awake 0", "awake 2 days", "awake 200h", "2h", "awakeness 2h"] {
            #expect(parse(text) == nil, "\(text)")
        }
    }

    @Test func formatsDurationsCompactly() {
        #expect(AwakeFormat.duration(45) == "45s")
        #expect(AwakeFormat.duration(5400) == "1h 30m")
        #expect(AwakeFormat.duration(90000) == "1d 1h")
        #expect(AwakeFormat.countdown(3661) == "1:01:01")
        #expect(AwakeFormat.countdown(59.2) == "1:00")
    }

    @Test func aTypedDurationStartsASession() throws {
        let awake = fake.module()
        let command = try #require(awake.results(for: "awake 2h").first)
        guard case .run(let run) = command.action else { Issue.record("expected run"); return }
        #expect(run() == "Keeping your Mac awake for 2h")
        #expect(awake.sessions.session?.kind == .duration(7200))
    }

    @Test func theToggleCommandFlipsBetweenStartAndEnd() throws {
        let awake = fake.module()
        #expect(awake.commands().first?.title == "Keep Mac Awake")
        guard case .run(let start) = try #require(awake.commands().first).action else { return }
        _ = start()
        let end = try #require(awake.commands().first)
        #expect(end.title == "End Keep Awake Session")
        #expect(end.presentation.accessory == "Active")
        guard case .run(let stop) = end.action else { return }
        _ = stop()
        #expect(!awake.sessions.isActive)
    }

    @Test func extendingIsOfferedOnlyForTimedSessions() {
        let awake = fake.module()
        awake.sessions.start(.indefinite)
        #expect(!awake.commands().contains { $0.id == "extend" })
        awake.sessions.start(.duration(600))
        #expect(awake.commands().contains { $0.id == "extend" })
        #expect(awake.extensionCommands().map(\.title) == ["Extend by 15m", "Extend by 30m", "Extend by 1h", "Extend by 2h"])
    }

    @Test func theSettingsCommandOpensThisModulesSettings() throws {
        let awake = fake.module()
        let settings = try #require(awake.commands().first { $0.id == "settings" })
        guard case .run(let run) = settings.action else { return }
        _ = run()
        #expect(awake.context.detachedHost?.openedSettings == ["awake"])
    }

    @Test func triggersCanBeSwitchedFromTheLauncher() throws {
        let awake = fake.module()
        let toggle = try #require(awake.commands().first { $0.id == "triggers" })
        guard case .run(let run) = toggle.action else { return }
        #expect(run() == "Triggers on")
        #expect(awake.settings.value.triggersEnabled)
    }
}
