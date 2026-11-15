import AppKit
import SwiftUI

/// Something a module adds to the launcher.
/// An extra thing to do with a command, listed in the launcher's ⌘K panel.
public struct ModuleAction {
    public var title: String
    public var symbol: String
    public var run: @MainActor () -> String?

    public init(_ title: String, symbol: String, run: @escaping @MainActor () -> String?) {
        self.title = title
        self.symbol = symbol
        self.run = run
    }
}

public struct ModuleCommand {
    /// How the row is drawn.
    public enum Display {
        case row
        /// A large card with a headline value, e.g. "23%" with the caption "CPU".
        case metric(value: String, caption: String)
    }

    public enum Action {
        /// Closes the launcher, then runs. A returned message is shown as a HUD.
        case run(@MainActor () -> String?)
        /// Opens a searchable list of more commands.
        case list(title: String, placeholder: String, @MainActor () -> [ModuleCommand])
    }

    public var id: String
    public var title: String
    public var subtitle: String?
    public var symbol: String
    public var color: Color
    /// Shows this file's Finder icon instead of the symbol (apps, documents).
    public var iconPath: String?
    public var keywords: [String]
    /// Text on the right of the row. Defaults to the module's name.
    public var accessory: String?
    public var action: Action
    /// More actions for ⌘K.
    public var extraActions: [ModuleAction]
    public var display: Display
    /// Text for the detail pane on the right of a list (a list shows the pane when any item has detail).
    public var detail: String?
    /// A file (image, GIF, movie…) shown as the row's thumbnail and as a large preview in the detail pane.
    public var previewPath: String?

    public init(id: String, title: String, subtitle: String? = nil, symbol: String, color: Color,
                iconPath: String? = nil, keywords: [String] = [], accessory: String? = nil, action: Action,
                extraActions: [ModuleAction] = [], display: Display = .row, detail: String? = nil,
                previewPath: String? = nil) {
        self.previewPath = previewPath
        self.extraActions = extraActions
        self.display = display
        self.detail = detail
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.color = color
        self.iconPath = iconPath
        self.keywords = keywords
        self.accessory = accessory
        self.action = action
    }
}

/// A feature that plugs into XCast: it adds launcher commands, items in XCast's
/// menu bar menu and its own settings, and can be turned off in Settings → Modules.
@MainActor
public protocol XCastModule: AnyObject {
    /// Stable identifier, used for preferences and result IDs.
    var id: String { get }
    var name: String { get }
    /// One sentence for Settings → Modules.
    var summary: String { get }
    var symbol: String { get }
    var color: Color { get }

    /// Called at launch (when enabled) and when the module is turned on. Must be cheap and
    /// silent: no permission prompts, no polling, no work until the user uses the module.
    func start()
    /// Called at quit and when the module is turned off. Must undo everything `start` did.
    func stop()

    /// Commands found by searching the launcher.
    func commands() -> [ModuleCommand]
    /// Extra results computed from what was typed, e.g. "awake 2h".
    func results(for query: String) -> [ModuleCommand]
    /// Items added to XCast's menu bar menu: one item with the module's submenu, optionally
    /// preceded by one urgent top-level action while something runs ("Stop Recording").
    /// Modules never create their own NSStatusItem; live state goes through
    /// `XCastHost.setMenuBarStatus`.
    func menuItems() -> [NSMenuItem]
    /// The module's page in XCast Settings. Use `SettingsTabs` when it needs several panes.
    func settingsView() -> AnyView?
    /// Permissions the module needs; listed together on the Permissions page.
    var permissions: [ModulePermission] { get }
    /// Shows the module's page in XCast Settings.
    func openSettings()
}

public extension XCastModule {
    func results(for query: String) -> [ModuleCommand] { [] }
    func menuItems() -> [NSMenuItem] { [] }
    func settingsView() -> AnyView? { nil }
    var permissions: [ModulePermission] { [] }
    func openSettings() { XCastHost.openSettings(id) }
}
