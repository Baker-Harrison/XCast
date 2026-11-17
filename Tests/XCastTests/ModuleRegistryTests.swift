import AppKit
import SwiftUI
import Testing
import XCastKit
@testable import XCast

@MainActor
struct ModuleRegistryTests {
    final class RecordingHost: XCastHosting {
        func openSettings(_ moduleID: String?) {}
        func openPermissions() {}
        func showHUD(_ message: String, symbol: String) {}
        func showLauncher() {}
        func presentEditor(_ editor: HostedEditor) {}
        func dismissEditor(_ editor: HostedEditor) {}
        func previousApp() -> NSRunningApplication? { nil }
        func setMenuBarStatus(_ status: MenuBarStatus?, for moduleID: String) {}
        func isMenuBarStatusVisible(_ moduleID: String) -> Bool { false }
        func requestPermission(_ permission: Permission, for moduleName: String) {}
    }

    final class HostObservingModule: XCastModule {
        let id = "test.host-observing.\(UUID().uuidString)"
        let name = "Host Observing"
        let summary = ""
        let symbol = "circle"
        let color = Color.gray
        private(set) var hostAtStart: XCastHosting?

        func start() { hostAtStart = XCastHost.current }
        func stop() {}
        func commands() -> [ModuleCommand] { [] }
    }

    @Test func modulesStartWithTheAppHostAlreadyInstalled() {
        let module = HostObservingModule()
        let host = RecordingHost()
        let registry = ModuleRegistry(modules: [module])
        defer {
            registry.stopAll()
            PreferenceStore.standard.removeObject(forKey: "module.\(module.id).enabled")
        }

        registry.startEnabled(hostedBy: host)

        #expect(module.hostAtStart === host)
    }

    @Test func staggeredStartDefersModulesUntilTheNextTurnThenStartsThem() async {
        let module = HostObservingModule()
        let host = RecordingHost()
        let registry = ModuleRegistry(modules: [module])
        defer {
            registry.stopAll()
            PreferenceStore.standard.removeObject(forKey: "module.\(module.id).enabled")
        }

        registry.startEnabled(hostedBy: host, staggered: true)
        #expect(module.hostAtStart == nil)

        try? await Task.sleep(for: .milliseconds(100))
        #expect(module.hostAtStart != nil)
    }
}
