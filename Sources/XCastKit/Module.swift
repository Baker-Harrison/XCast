import AppKit
import SwiftUI

/// Something a module adds to the launcher.
/// An extra thing to do with a command, listed in the launcher's ⌘K panel.
/// A keyboard shortcut for a module action in the launcher ("c" with ⌘ = ⌘C, "\u{7F}" = ⌫).
public struct ModuleShortcut: Sendable {
    public var key: String
    public var modifiers: NSEvent.ModifierFlags
    public init(_ key: String, _ modifiers: NSEvent.ModifierFlags) {
        self.key = key
        self.modifiers = modifiers
    }
    public static func command(_ key: String) -> ModuleShortcut { ModuleShortcut(key, .command) }
    public static let commandDelete = ModuleShortcut("\u{7F}", .command)
}

public struct ModuleAction {
    public var title: String
    public var symbol: String
    /// Shown in red (Delete, Discard…).
    public var isDestructive: Bool
    /// Leaves the launcher open and refreshes the list (deleting one item of many), instead of
    /// closing it. The returned message shows in the launcher's footer.
    public var keepsLauncherOpen: Bool
    public var shortcut: ModuleShortcut?
    /// Shown as a button on a grid tile while the pointer is over it.
    public var showsOnHover: Bool
    public var run: @MainActor () -> String?

    public init(_ title: String, symbol: String, isDestructive: Bool = false, keepsLauncherOpen: Bool = false,
                shortcut: ModuleShortcut? = nil, showsOnHover: Bool = false,
                run: @escaping @MainActor () -> String?) {
        self.title = title
        self.symbol = symbol
        self.isDestructive = isDestructive
        self.keepsLauncherOpen = keepsLauncherOpen
        self.shortcut = shortcut
        self.showsOnHover = showsOnHover
        self.run = run
    }
}

public struct ModuleLiveList {
    public var refreshInterval: TimeInterval
    public var initialSelection: String?
    public var didAppear: @MainActor () -> Void
    public var didDisappear: @MainActor () -> Void

    public init(refreshInterval: TimeInterval, initialSelection: String? = nil,
                didAppear: @escaping @MainActor () -> Void, didDisappear: @escaping @MainActor () -> Void) {
        self.refreshInterval = refreshInterval
        self.initialSelection = initialSelection
        self.didAppear = didAppear
        self.didDisappear = didDisappear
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
        case runInLauncher(@MainActor () -> String?)
        /// Opens a searchable list of more commands.
        case list(title: String, placeholder: String, @MainActor () -> [ModuleCommand])
        /// Opens a searchable grid of large previews (`previewPath`), grouped by `section`.
        case grid(title: String, placeholder: String, columns: Int, @MainActor () -> [ModuleCommand])
        case liveList(title: String, placeholder: String, live: ModuleLiveList, @MainActor () -> [ModuleCommand])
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
    public var detailView: (@MainActor () -> AnyView)?
    /// A file (image, GIF, movie…) shown as the row's thumbnail and as a large preview in the detail pane.
    public var previewPath: String?
    /// Heading this command is grouped under in a list or grid ("Today", "Yesterday"…).
    /// Consecutive commands with the same section form one group.
    public var section: String?
    /// A short label drawn over a grid tile's preview ("GIF", "VIDEO").
    public var badge: String?
    /// Name of the main action (↵) when it should differ from the title ("Annotate", "Edit Video").
    public var actionTitle: String?

    public init(id: String, title: String, subtitle: String? = nil, symbol: String, color: Color,
                iconPath: String? = nil, keywords: [String] = [], accessory: String? = nil, action: Action,
                extraActions: [ModuleAction] = [], display: Display = .row, detail: String? = nil,
                previewPath: String? = nil, section: String? = nil, badge: String? = nil, actionTitle: String? = nil,
                detailView: (@MainActor () -> AnyView)? = nil) {
        self.detailView = detailView
        self.actionTitle = actionTitle
        self.previewPath = previewPath
        self.section = section
        self.badge = badge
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
