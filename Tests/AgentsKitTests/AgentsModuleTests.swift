import Foundation
import Testing
import XCastCore
import XCastKit
@testable import AgentsKit

@MainActor
struct AgentsModuleTests {
    private final class Notices { var posted: [(String, String, String)] = [] }

    private func module(_ context: ModuleContext = .sandboxed("agents"), notices: Notices = Notices()) -> AgentsModule {
        let store = AgentStore(files: JSONFileStore(directory: context.supportDirectory),
                               preferences: AgentPreferences(store: context.preferences),
                               postNotification: { notices.posted.append(($0, $1, $2)) },
                               locateClaude: { _ in nil })
        return AgentsModule(context: context, store: store)
    }

    @Test func perKeySettingsFromEarlierVersionsAreCarriedOver() {
        let context = ModuleContext.sandboxed("agents-migration")
        context.preferences.set(false, forKey: "agents.notifies")
        context.preferences.set(7, forKey: "agents.maxConcurrent")
        context.preferences.set("sonnet", forKey: "agents.titleModel")
        let preferences = AgentPreferences(store: context.preferences)
        #expect(!preferences.notifies)
        #expect(preferences.maxConcurrentThreads == 7)
        #expect(preferences.titleModel == "sonnet")
        #expect(preferences.idleShutdownMinutes == 10)
    }

    @Test func preferencesPersistThroughTheSharedStore() {
        let context = ModuleContext.sandboxed("agents-persist")
        AgentPreferences(store: context.preferences).autoTitles = true
        #expect(AgentPreferences(store: context.preferences).autoTitles)
    }

    @Test func folderOptionsFallBackToTheDefaults() {
        let preferences = AgentPreferences(store: .isolated(named: "agents-options-\(UUID().uuidString)"))
        var custom = LaunchOptions.standard
        custom.ultracode.toggle()
        #expect(preferences.options(for: "/work") == preferences.defaultOptions)
        preferences.remember(custom, for: "/work")
        #expect(preferences.options(for: "/work") == custom)
        #expect(preferences.options(for: "/other") == preferences.defaultOptions)
    }

    @Test func favoritesToggle() {
        let preferences = AgentPreferences(store: .isolated(named: "agents-favorites-\(UUID().uuidString)"))
        preferences.toggleFavorite("opus")
        #expect(preferences.favoriteModels == ["opus"])
        preferences.toggleFavorite("opus")
        #expect(preferences.favoriteModels.isEmpty)
    }

    @Test func aGreaterThanPrefixAsksClaudeDirectly() {
        let agents = module()
        #expect(agents.results(for: "> fix the build").first?.subtitle == "“fix the build”")
        #expect(agents.results(for: ">").isEmpty)
        #expect(agents.fallbackResults(for: "refactor this").first?.title == "Ask Claude Code")
        #expect(agents.fallbackResults(for: "> no").isEmpty)
    }

    @Test func launcherHighlightsCanBeHidden() {
        let agents = module()
        #expect(agents.launcherHighlights().last?.id == "new-thread")
        agents.store.preferences.showsInLauncherRoot = false
        #expect(agents.launcherHighlights().isEmpty)
    }

    @Test func threadsAppearInTheThreadListWithTheirActions() throws {
        let agents = module()
        _ = agents.store.startThread(in: NSTemporaryDirectory(), prompt: "hello", options: .standard)
        let list = try #require(agents.commands().first { $0.id == "threads" })
        guard case .liveList(_, _, _, let provider) = list.action else { Issue.record("expected live list"); return }
        let row = try #require(provider().first)
        #expect(row.presentation.actionTitle == "Open Thread")
        #expect(row.extraActions.map(\.title).contains("Archive"))
        #expect(agents.commands().first { $0.id == "threads" }?.subtitle == "1 thread")
    }

    @Test func stoppingBeforeStartingIsHarmless() {
        let agents = module()
        agents.stop()
        #expect(!agents.started)
    }
}
