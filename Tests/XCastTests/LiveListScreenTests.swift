import SwiftUI
import Testing
import XCastKit
@testable import XCast

@MainActor
struct LiveListScreenTests {
    final class StubModule: XCastModule {
        let id = "test.live-list"
        let name = "Live List"
        let summary = ""
        let symbol = "circle"
        let color = Color.gray
        func start() {}
        func stop() {}
        func commands() -> [ModuleCommand] { [] }
    }

    final class Lifecycle {
        var appearances = 0
        var disappearances = 0
    }

    private func screen(selecting id: String?, lifecycle: Lifecycle, refreshInterval: TimeInterval = 60) -> ModuleListScreen {
        let live = ModuleLiveList(refreshInterval: refreshInterval, initialSelection: id,
                                  didAppear: { lifecycle.appearances += 1 },
                                  didDisappear: { lifecycle.disappearances += 1 })
        return ModuleListScreen(title: "Stats", placeholder: "Filter", module: StubModule(), live: live) {
            ["cpu", "memory"].map { name in
                ModuleCommand(id: name, title: name, icon: .symbol("circle", .gray), action: .runInLauncher { nil })
                    .detailView { AnyView(Text(name)) }
            }
        }
    }

    @Test func liveListReportsWhenItAppearsAndDisappears() {
        let lifecycle = Lifecycle()
        let screen = screen(selecting: nil, lifecycle: lifecycle)

        screen.didAppear()
        #expect(lifecycle.appearances == 1)
        screen.didDisappear()
        #expect(lifecycle.disappearances == 1)
    }

    @Test func liveListRefreshesOnItsInterval() async throws {
        let lifecycle = Lifecycle()
        let screen = screen(selecting: nil, lifecycle: lifecycle, refreshInterval: 0.05)
        var updates = 0
        screen.onUpdate = { updates += 1 }

        screen.didAppear()
        let deadline = ContinuousClock.now + .seconds(3)
        while updates < 2, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        screen.didDisappear()
        let afterClose = updates
        try await Task.sleep(for: .milliseconds(200))

        #expect(updates >= 2)
        #expect(updates == afterClose)
    }

    @Test func liveListOpensOnTheRequestedItem() {
        let screen = screen(selecting: "memory", lifecycle: Lifecycle())
        let ids = screen.sections(for: "").flatMap(\.items).map(\.id)

        #expect(ids.contains(screen.initialSelectionID ?? ""))
        #expect(screen.initialSelectionID == "list:Stats:memory")
    }

    @Test func listWithOnlyDetailViewsShowsTheDetailPane() {
        let screen = screen(selecting: nil, lifecycle: Lifecycle())
        _ = screen.sections(for: "")

        #expect(screen.showsDetailPane)
        #expect(screen.sections(for: "").flatMap(\.items).allSatisfy { $0.detail?.view != nil })
    }
}
