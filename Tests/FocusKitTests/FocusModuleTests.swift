import Foundation
import Synchronization
import Testing
import XCastKit
@testable import FocusKit

@MainActor
struct FocusModuleTests {
    let context = ModuleContext.sandboxed("focus")

    private func module(storage: Bool = false) -> FocusModule {
        let store = storage ? FocusStorage(supportDirectory: context.supportDirectory, blocker: WebsiteBlocker(change: { _, _ in nil })) : nil
        return FocusModule(context: context, model: FocusModel(defaults: context.preferences, storage: store))
    }

    private func run(_ command: ModuleCommand?) -> String? {
        guard case .run(let action)? = command?.action else { return nil }
        return action()
    }

    @Test func disablingWhileAnEnableIsQueuedAlwaysAppliesRemovalLast() async {
        let requests = Mutex<[Bool]>([])
        let entered = AsyncStream<Void>.makeStream()
        let release = DispatchSemaphore(value: 0)
        let blocker = WebsiteBlocker { _, enabled in
            requests.withLock { $0.append(enabled) }
            if enabled { entered.continuation.finish(); release.wait() }
            return enabled ? nil : "Removal denied"
        }
        blocker.apply(sites: ["example.org"], enabled: true)
        for await _ in entered.stream {}
        blocker.apply(sites: [], enabled: false)
        release.signal()
        let problem = await blocker.finish()
        #expect(problem == "Removal denied")
        #expect(requests.withLock { $0 } == [true, false])
    }

    @Test func idleCommandsOfferToStartFocusAndBreaks() {
        let ids = module().commands().map(\.id)
        #expect(ids.starts(with: ["start", "break", "long-break"]))
        #expect(!ids.contains("status"))
        #expect(!ids.contains("pause"))
    }

    @Test func aRunningSessionShowsItsCountdownAsAMetric() {
        let focus = module()
        focus.model.start(.tomato, minutes: 25)
        let status = focus.commands().first
        #expect(status?.id == "status")
        guard case .metric(let value, let caption)? = status?.presentation.style else {
            Issue.record("status should be a metric")
            return
        }
        #expect(value == focus.model.bigTime)
        #expect(caption.hasPrefix(Activity.tomato.title))
        #expect(status?.extraActions.map(\.title).contains("Pause") == true)
    }

    @Test func quickStartQueriesStartSessionsOfThatLength() {
        let focus = module()
        let quick = focus.results(for: "focus 45").first
        #expect(quick?.title == "Start 45-Minute Focus Session")
        #expect(run(quick) == "Focusing for 45 min")
        #expect(focus.model.planned == 45 * 60)
    }

    @Test func goalQueriesSetTheGoal() {
        let focus = module()
        #expect(run(focus.results(for: "goal Ship the release").first) == "Goal set")
        #expect(focus.model.goal == "Ship the release")
    }

    @Test func pauseAndStopCommandsDriveTheTimer() {
        let focus = module()
        focus.model.start(.shortBreak, minutes: 5)
        #expect(run(focus.commands().first { $0.id == "pause" }) == "Focus Timer paused")
        #expect(focus.model.isPaused)
        #expect(run(focus.commands().first { $0.id == "stop" }) == "Break stopped")
        #expect(focus.model.phase == nil)
    }

    @Test func blockingCanBeToggledFromTheLauncher() {
        let focus = module()
        #expect(run(focus.commands().first { $0.id == "blocking" }) == "Focus blocking on")
        #expect(focus.model.blockingEnabled)
    }

    @Test func theSettingsCommandOpensFocusSettings() {
        let focus = module()
        _ = run(focus.commands().first { $0.id == "settings" })
        #expect(context.detachedHost?.openedSettings == ["focus"])
    }

    @Test func settingsAreStoredThroughTheSharedSettingsStore() {
        let focus = module()
        focus.model.tomatoMinutes = 30
        #expect(focus.model.settingsStore.value.tomatoMinutes == 30)
        #expect(context.preferences.data(forKey: FocusModel.settingsKey) != nil)
    }

    @Test func settingsWrittenBeforeNewFieldsExistedStillLoad() throws {
        let old = #"{"tomatoMinutes":40,"shortBreakMinutes":5,"longBreakMinutes":15,"tomatoesUntilLong":4,"endMode":"ask","showMenuClock":true,"hideSeconds":false,"alwaysShowBreakTimer":true,"pinOnTop":false,"playSound":true,"blockingEnabled":false,"blockedSites":[],"blockedApps":[],"hotkey":"controlOptionT","goal":"","completedTomatoesInCycle":0,"nextIsBreak":false}"#
        context.preferences.set(Data(old.utf8), forKey: FocusModel.settingsKey)
        let focus = module()
        #expect(focus.model.tomatoMinutes == 40)
        #expect(focus.model.hotkey == .controlCommandT)
        #expect(focus.model.showStatusItem)
    }

    @Test func completedSessionsArePersistedToTheModulesFolder() throws {
        let focus = module(storage: true)
        focus.model.start(.tomato, minutes: 1)
        focus.model.stop()
        focus.model.deactivate()
        let reloaded = FocusStorage(supportDirectory: context.supportDirectory, blocker: WebsiteBlocker(change: { _, _ in nil })).loadSessions()
        #expect(reloaded.count == focus.model.sessions.count)
        #expect(FileManager.default.fileExists(atPath: context.supportDirectory.appendingPathComponent("Focus Timer").path))
    }

    @Test func startingAndStoppingTheModuleManagesTheMenuBarStatus() {
        let focus = module()
        focus.start()
        focus.model.start(.tomato, minutes: 25)
        focus.controller?.refreshStatus()
        #expect(context.detachedHost?.isMenuBarStatusVisible("focus") == true)
        focus.stop()
        #expect(context.detachedHost?.isMenuBarStatusVisible("focus") == false)
    }
}
