import SwiftUI
import Testing
import XCastKit
@testable import XCast

@MainActor
struct SearchListScreenTests {
    final class StubModule: XCastModule {
        let id = "test.search-list"
        let name = "Search List"
        let summary = ""
        let symbol = "circle"
        let color = Color.gray
        func start() {}
        func stop() {}
        func commands() -> [ModuleCommand] { [] }
    }

    @Test func searchListsAskTheModuleForEveryQueryAndKeepItsOrder() {
        var received: [String] = []
        let screen = ModuleListScreen(title: "Folders", placeholder: "Path", module: StubModule(), live: nil) { query in
            received.append(query)
            return ["~/Developer/", "~/Documents/"].map { path in
                ModuleCommand(id: path, title: path, symbol: "folder", color: .gray, action: .runInLauncher { nil },
                              section: "Folders", completion: path)
            }
        }
        let sections = screen.sections(for: "~/D")
        #expect(received == ["~/D"])
        #expect(sections.flatMap(\.items).map(\.title) == ["~/Developer/", "~/Documents/"])
        #expect(sections.flatMap(\.items).first?.completion == "~/Developer/")
        #expect(sections.first?.title == "Folders")
    }

    @Test func highlightsFromModulesBecomeLauncherItems() {
        final class HighlightModule: XCastModule {
            let id = "test.highlights"
            let name = "Agents"
            let summary = ""
            let symbol = "circle"
            let color = Color.gray
            func start() {}
            func stop() {}
            func commands() -> [ModuleCommand] { [] }
            func launcherHighlights() -> [ModuleCommand] {
                [ModuleCommand(id: "t1", title: "Needs you", symbol: "circle", color: .orange, action: .runInLauncher { nil })]
            }
        }
        let registry = ModuleRegistry(modules: [HighlightModule()])
        let sections = registry.highlightSections()
        #expect(sections.map(\.name) == ["Agents"])
        #expect(sections.first?.items.first?.id == "highlight:test.highlights:t1")
    }
}
