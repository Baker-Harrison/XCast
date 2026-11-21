import SwiftUI
import Testing
import XCastKit
@testable import XCast

@MainActor
struct ModuleHighlightTests {
    @Test func highlightsFromModulesBecomeLauncherItems() {
        final class HighlightModule: XCastModule {
            let id = "test.highlights"
            let name = "Highlights"
            let summary = ""
            let symbol = "circle"
            let color = Color.gray
            func start() {}
            func stop() {}
            func commands() -> [ModuleCommand] { [] }
            func fallbackResults(for query: String) -> [ModuleCommand] {
                [ModuleCommand(id: "ask", title: "Ask about \(query)", icon: .symbol("circle", .orange), action: .runInLauncher { nil })]
            }
            func launcherHighlights() -> [ModuleCommand] {
                [ModuleCommand(id: "t1", title: "Needs you", icon: .symbol("circle", .orange), action: .runInLauncher { nil })]
            }
        }
        let registry = ModuleRegistry(context: .sandboxed("highlights"), modules: [HighlightModule()])
        let sections = registry.highlightSections()
        #expect(sections.map(\.name) == ["Highlights"])
        #expect(sections.first?.items.first?.id == "highlight:test.highlights:t1")
        #expect(registry.fallbackItems("refactor").map(\.title) == ["Ask about refactor"])
    }
}
