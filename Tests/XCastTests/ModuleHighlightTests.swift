import SwiftUI
import Testing
import XCastKit
@testable import XCast

@MainActor
struct ModuleHighlightTests {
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
