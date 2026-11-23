import AppKit
import SwiftUI

@MainActor
public protocol XCastModule: AnyObject {
    var id: String { get }
    var name: String { get }
    var summary: String { get }
    var symbol: String { get }
    var color: Color { get }

    func start()
    func stop()

    func commands() -> [ModuleCommand]
    func results(for query: String) -> [ModuleCommand]
    func launcherHighlights() -> [ModuleCommand]
    func livePills() -> [ModuleLivePill]
    func workspace() -> ModuleWorkspace?
    func fallbackResults(for query: String) -> [ModuleCommand]
    func menuItems() -> [NSMenuItem]
    func settingsView() -> AnyView?
    var permissions: [ModulePermission] { get }
    func releaseMemory()
}

public extension XCastModule {
    func results(for query: String) -> [ModuleCommand] { [] }
    func launcherHighlights() -> [ModuleCommand] { [] }
    func livePills() -> [ModuleLivePill] { [] }
    func workspace() -> ModuleWorkspace? { nil }
    func fallbackResults(for query: String) -> [ModuleCommand] { [] }
    func menuItems() -> [NSMenuItem] { [] }
    func settingsView() -> AnyView? { nil }
    var permissions: [ModulePermission] { [] }
    func releaseMemory() {}
}
