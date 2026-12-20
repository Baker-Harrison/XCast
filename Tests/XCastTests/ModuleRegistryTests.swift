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
        var onStart: (() -> Void)?
        private(set) var started = false
        private(set) var stopped = false

        init(context: ModuleContext) {
            self.context = context
        }

        func start() { started = true; onStart?() }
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

    @Test func stopCancelsQueuedStartup() async {
        let context = ModuleContext.sandboxed("registry-stop")
        let module = ObservingModule(context: context)
        let registry = ModuleRegistry(context: context, modules: [module])
        registry.startEnabled(staggered: true)
        registry.stopAll()
        await withCheckedContinuation { continuation in MainThread.next { continuation.resume() } }
        #expect(!module.started)
    }

    @Test func staggeredStartDefersModulesUntilTheNextTurnThenStartsThem() async {
        let context = ModuleContext.sandboxed("registry-staggered")
        let module = ObservingModule(context: context)
        let registry = ModuleRegistry(context: context, modules: [module])
        defer { registry.stopAll() }

        await withCheckedContinuation { continuation in
            module.onStart = { continuation.resume() }
            registry.startEnabled(staggered: true)
            #expect(!module.started)
        }
        #expect(module.started)
    }
}
