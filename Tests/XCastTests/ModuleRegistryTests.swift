import AppKit
import SwiftUI
import Testing
import XCastKit
@testable import XCast

@MainActor
struct ModuleRegistryTests {
    final class ObservingModule: XCastModule {
        let id = "test.observing.\(UUID().uuidString)"
        let name = "Observing"
        let summary = ""
        let symbol = "circle"
        let color = Color.gray
        let context: ModuleContext
        private(set) var started = false
        private(set) var stopped = false

        init(context: ModuleContext) {
            self.context = context
        }

        func start() { started = true }
        func stop() { stopped = true }
        func commands() -> [ModuleCommand] { [] }
    }

    @Test func modulesStartWithInjectedContext() {
        let context = ModuleContext.sandboxed("registry-start")
        let module = ObservingModule(context: context)
        let registry = ModuleRegistry(context: context, modules: [module])
        defer { registry.stopAll() }

        registry.startEnabled()

        #expect(module.started)
        #expect(module.context.host === context.host)
    }

    @Test func staggeredStartDefersModulesUntilTheNextTurnThenStartsThem() async {
        let context = ModuleContext.sandboxed("registry-staggered")
        let module = ObservingModule(context: context)
        let registry = ModuleRegistry(context: context, modules: [module])
        defer { registry.stopAll() }

        registry.startEnabled(staggered: true)
        #expect(!module.started)

        try? await Task.sleep(for: .milliseconds(100))
        #expect(module.started)
    }
}
