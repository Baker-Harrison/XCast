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
    func command(_ id: String, _ title: String, subtitle: String? = nil, symbol: String,
                 keywords: [String] = [], run: @escaping @MainActor () -> String?) -> ModuleCommand {
        ModuleCommand(id: id, title: title, subtitle: subtitle, icon: .symbol(symbol, color), keywords: keywords, action: .run(run))
    }

    func submenu(delegate: NSMenuDelegate, icon: String? = nil, autoenablesItems: Bool = false,
                 configure: (NSMenu) -> Void = { _ in }) -> NSMenuItem {
        let menu = NSMenu()
        menu.delegate = delegate
        menu.autoenablesItems = autoenablesItems
        let item = NSMenuItem(title: name, action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: icon ?? symbol, accessibilityDescription: nil)
        item.submenu = menu
        configure(menu)
        return item
    }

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
