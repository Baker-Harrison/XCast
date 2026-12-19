import SwiftUI
import Testing
import XCastKit
@testable import XCast

@MainActor
struct WorkspaceRedesignTests {
    final class StubWorkspaceModule: XCastModule {
        let id: String
        let name: String
        let summary = ""
        let symbol = "star.fill"
        let color = Color.blue
        var pills: [ModuleLivePill] = []
        var appeared = 0
        var disappeared = 0

        init(id: String, name: String) {
            self.id = id
            self.name = name
        }

        func start() {}
        func stop() {}
        func commands() -> [ModuleCommand] {
            [ModuleCommand(id: "cmd-1", title: "\(name) Action", icon: .symbol(symbol, color), action: .run { nil })]
        }
        func livePills() -> [ModuleLivePill] { pills }
        func workspace() -> ModuleWorkspace? {
            ModuleWorkspace(
                id: id,
                title: name,
                symbol: symbol,
                tint: color,
                onAppear: { [weak self] in self?.appeared += 1 },
                onDisappear: { [weak self] in self?.disappeared += 1 },
                makeView: { AnyView(Text(self.name)) }
            )
        }
    }

    private func makeViewModel(modules: [XCastModule]) -> LauncherViewModel {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xcast-ws-\(UUID().uuidString)", isDirectory: true)
        let env = AppEnvironment(host: DetachedHost(), preferences: .isolated(named: "ws-\(UUID().uuidString)"),
                                 supportDirectory: dir, modules: modules)
        return LauncherViewModel(environment: env)
    }

    @Test func emptyHomeDoesNotDumpAllModuleCommandsButSearchFindsThem() {
        let mod = StubWorkspaceModule(id: "focus", name: "Focus")
        let vm = makeViewModel(modules: [mod])
        vm.prepareForShow()

        let emptyIDs = vm.sections.map(\.id)
        #expect(!emptyIDs.contains("module-focus"))

        vm.query = "Focus Action"
        #expect(vm.items.contains { $0.title == "Focus Action" })
    }

    @Test func pinnedCommandsSurviveReopeningAndNeverDuplicateSuggestions() {
        let vm = makeViewModel(modules: [StubWorkspaceModule(id: "focus", name: "Focus")])
        vm.prepareForShow()
        vm.togglePin("tool:focus")
        vm.didHide()
        vm.prepareForShow()
        #expect(vm.sections.first(where: { $0.id == "pinned" })?.items.map(\.id) == ["cmd:clipboard-history", "tool:focus"])
        #expect(vm.items.filter { $0.id == "tool:focus" }.count == 1)
        vm.togglePin("tool:focus")
        #expect(!vm.homePins.contains("tool:focus"))
    }

    @Test func directoryRestoresSearchSelectionAndSizeAfterPlayback() {
        let vm = makeViewModel(modules: [StubWorkspaceModule(id: "media", name: "Media")])
        vm.prepareForShow()
        let homeSize = vm.contentSize
        vm.push(ToolDirectory(environment: vm.environment))
        vm.query = "Now Playing"
        let id = "tool:media"
        #expect(vm.items.contains { $0.id == id })
        vm.selectedID = id
        vm.openWorkspace("media")
        #expect(vm.contentSize.width < homeSize.width)
        #expect(vm.contentSize.height < homeSize.height)
        vm.pop()
        #expect(vm.currentScreen is ToolDirectory)
        #expect(vm.query == "Now Playing")
        #expect(vm.selectedID == id)
        #expect(vm.contentSize == homeSize)
        vm.pop()
        #expect(vm.isAtRoot)
    }

    @Test func homeMetricsShowOnlyAvailableReadings() {
        var item = ResultItem(id: "memory", title: "Memory Usage", icon: .symbol("memorychip", .gray), actions: [])
        item.style = .metric(value: "…", caption: "Memory", symbol: "memorychip", color: .gray)
        #expect(RootScreen.asRow(item).accessory == nil)
        item.style = .metric(value: "62%", caption: "Memory", symbol: "memorychip", color: .gray)
        #expect(RootScreen.asRow(item).accessory == "62%")
        #expect(RootScreen.asRow(item).style == .standard)
    }

    @Test func livePillsSortByPriorityDescending() {
        let low = StubWorkspaceModule(id: "media", name: "Media")
        low.pills = [ModuleLivePill(id: "p1", moduleID: "media", title: "Song", symbol: "music.note", tint: .green, priority: 40, openAction: {})]
        let high = StubWorkspaceModule(id: "capture", name: "Capture")
        high.pills = [ModuleLivePill(id: "p2", moduleID: "capture", title: "0:12", symbol: "record.circle", tint: .red, priority: 100, openAction: {})]

        let vm = makeViewModel(modules: [low, high])
        vm.prepareForShow()

        #expect(vm.livePills.map(\.id) == ["p2", "p1"])
        #expect(vm.dockWorkspaces.map(\.id) == ["clipboard", "capture", "media"])
        #expect(vm.dockWorkspaces.map { $0.activity?.id } == [nil, "p2", "p1"])
    }

    @Test func openWorkspacePushesAndPopDismissesWithLifecycle() {
        let mod = StubWorkspaceModule(id: "focus", name: "Focus")
        let vm = makeViewModel(modules: [mod])
        vm.prepareForShow()

        vm.openWorkspace("focus")
        #expect(vm.isInWorkspace)
        #expect(vm.currentScreen.title == "Focus")
        #expect(mod.appeared == 1)

        vm.pop()
        #expect(vm.isAtRoot)
        #expect(mod.disappeared == 1)
    }
}
