import Carbon.HIToolbox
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
        func results(for query: String) -> [ModuleCommand] { commands() }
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

    @Test func rootExcludesCommandsEvenForExactMatches() {
        let mod = StubWorkspaceModule(id: "focus", name: "Focus")
        let vm = makeViewModel(modules: [mod])
        vm.prepareForShow()

        #expect(vm.sections.isEmpty)
        #expect(vm.selectedItem == nil)
        #expect(vm.contentSize == LauncherWindowController.searchSize)

        vm.query = "Focus Action"
        #expect(!vm.items.contains { $0.title == "Focus Action" })
        #expect(vm.sections.contains { $0.id == "fallback" })
        #expect(vm.contentSize.height > LauncherWindowController.searchSize.height)
        vm.query = "  "
        #expect(vm.items.isEmpty)
        #expect(vm.contentSize == LauncherWindowController.searchSize)
        vm.query = "zzzxxyyy123456"
        #expect(vm.items.count == 1)
        #expect(vm.sections.first?.id == "fallback")
        #expect(vm.selectedActions.contains { $0.title == "Search Emoji" })
        vm.query = ""
        #expect(vm.selectedID == nil)
    }

    @Test func rootKeepsToolsInTheDirectory() {
        let vm = makeViewModel(modules: [StubWorkspaceModule(id: "focus", name: "Focus")])
        vm.prepareForShow()
        for query in ["t", "Snippets", "Focus", "Left Half", "timer 7"] {
            vm.query = query
            #expect(!vm.items.contains { $0.id.hasPrefix("cmd:") || $0.id.hasPrefix("tool:") || $0.id.hasPrefix("module:") })
        }
        vm.push(ToolDirectory(environment: vm.environment))
        vm.query = "Focus Action"
        #expect(vm.items.contains { $0.title == "Focus Action" })
    }

    @Test func playbackRequiresAnExplicitQuery() {
        let vm = makeViewModel(modules: [StubWorkspaceModule(id: "media", name: "Media")])
        vm.prepareForShow()
        vm.query = "t"
        #expect(!vm.items.contains { $0.title == "Media Action" })
        vm.query = "music"
        #expect(vm.items.first?.title == "Media Action")
    }

    @Test func statusMenuOpensAllToolsWithoutModuleSubmenus() {
        let vm = makeViewModel(modules: [StubWorkspaceModule(id: "focus", name: "Focus")])
        vm.prepareForShow()
        let menu = NSMenu()
        menu.autoenablesItems = false
        MenuBarController.populate(menu, shortcut: .defaultLauncher, open: {}, allTools: vm.openAllTools, settings: {})
        #expect(menu.items.map(\.title) == ["Open XCast", "All Tools", "", "Settings…", "Quit XCast"])
        #expect(menu.items[2].isSeparatorItem)
        #expect(menu.items.allSatisfy { $0.submenu == nil && ($0.isSeparatorItem || $0.image != nil) })
        #expect(menu.items.map(\.keyEquivalent) == [" ", "", "", ",", "q"])
        #expect(menu.items[0].keyEquivalentModifierMask == .option)
        menu.performActionForItem(at: 1)
        #expect(vm.currentScreen is ToolDirectory)
        menu.performActionForItem(at: 1)
        vm.pop()
        #expect(vm.isAtRoot)
    }

    @Test func directoryOpensFromAnExplicitSearch() throws {
        let vm = makeViewModel(modules: [])
        vm.prepareForShow()
        vm.query = "to"
        #expect(!vm.items.contains { $0.id == "cmd:all-tools" })
        vm.query = "Tools"
        let tools = try #require(vm.items.first)
        #expect(tools.id == "cmd:all-tools")
        vm.run(tools)
        #expect(vm.currentScreen is ToolDirectory)
    }

    @Test func pinnedCommandsSurviveReopeningAndNeverDuplicateSuggestions() {
        let vm = makeViewModel(modules: [StubWorkspaceModule(id: "focus", name: "Focus")])
        vm.prepareForShow()
        vm.togglePin("tool:focus")
        vm.didHide()
        vm.prepareForShow()
        #expect(vm.sections.isEmpty)
        vm.push(ToolDirectory(environment: vm.environment))
        #expect(vm.sections.first(where: { $0.id == "pinned" })?.items.map(\.id) == ["cmd:clipboard-history", "tool:focus"])
        #expect(vm.items.filter { $0.id == "tool:focus" }.count == 1)
        vm.togglePin("tool:focus")
        #expect(!vm.homePins.contains("tool:focus"))
    }

    @Test func directoryRestoresSearchSelectionAndSizeAfterPlayback() throws {
        let vm = makeViewModel(modules: [StubWorkspaceModule(id: "media", name: "Media")])
        vm.prepareForShow()
        vm.push(ToolDirectory(environment: vm.environment))
        let directorySize = vm.contentSize
        vm.query = "Now Playing"
        let id = "tool:media"
        #expect(vm.items.contains { $0.id == id })
        vm.selectedID = id
        vm.openWorkspace("media")
        #expect(vm.contentSize == CGSize(width: 340, height: 416))
        let escape = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                  windowNumber: 0, context: nil, characters: "\u{1B}",
                                                  charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: UInt16(kVK_Escape)))
        #expect(vm.handleKeyDown(escape))
        #expect(vm.currentScreen is ToolDirectory)
        #expect(vm.query == "Now Playing")
        #expect(vm.selectedID == id)
        #expect(vm.contentSize == directorySize)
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

        #expect(vm.environment.modules.livePills().map(\.id) == ["p2", "p1"])
        #expect(vm.dockWorkspaces.map(\.id) == ["clipboard", "capture", "media"])
    }

    @Test func moduleSubmenuPreservesDelegateAndInitialContents() throws {
        final class Delegate: NSObject, NSMenuDelegate {}
        let delegate = Delegate()
        let module = StubWorkspaceModule(id: "focus", name: "Focus")
        let item = module.submenu(delegate: delegate) { $0.addItem(withTitle: "Start", action: nil, keyEquivalent: "") }
        let menu = try #require(item.submenu)
        #expect(item.title == module.name)
        #expect(menu.delegate === delegate)
        #expect(!menu.autoenablesItems)
        #expect(menu.items.map(\.title) == ["Start"])
        #expect(module.submenu(delegate: delegate, autoenablesItems: true).submenu?.autoenablesItems == true)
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

        vm.query = "Focus"
        vm.openWorkspace("focus")
        vm.didHide()
        vm.prepareForShow()
        #expect(vm.isAtRoot)
        #expect(vm.query.isEmpty)
        #expect(mod.disappeared == 2)
        vm.didHide()
    }
}
