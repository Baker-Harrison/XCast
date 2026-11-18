import AppKit
import SwiftUI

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
    public var isDestructive: Bool
    public var keepsLauncherOpen: Bool
    public var shortcut: ModuleShortcut?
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
    public enum Display {
        case row
        case metric(value: String, caption: String)
    }

    public enum Action {
        case run(@MainActor () -> String?)
        case runInLauncher(@MainActor () -> String?)
        case list(title: String, placeholder: String, @MainActor () -> [ModuleCommand])
        case grid(title: String, placeholder: String, columns: Int, @MainActor () -> [ModuleCommand])
        case liveList(title: String, placeholder: String, live: ModuleLiveList, @MainActor () -> [ModuleCommand])
        case search(title: String, placeholder: String, live: ModuleLiveList?, @MainActor (String) -> [ModuleCommand])
    }

    public var id: String
    public var title: String
    public var subtitle: String?
    public var symbol: String
    public var color: Color
    public var iconPath: String?
    public var keywords: [String]
    public var accessory: String?
    public var action: Action
    public var extraActions: [ModuleAction]
    public var display: Display
    public var detail: String?
    public var detailView: (@MainActor () -> AnyView)?
    public var previewPath: String?
    public var section: String?
    public var badge: String?
    public var actionTitle: String?
    public var completion: String?

    public init(id: String, title: String, subtitle: String? = nil, symbol: String, color: Color,
                iconPath: String? = nil, keywords: [String] = [], accessory: String? = nil, action: Action,
                extraActions: [ModuleAction] = [], display: Display = .row, detail: String? = nil,
                previewPath: String? = nil, section: String? = nil, badge: String? = nil, actionTitle: String? = nil,
                completion: String? = nil, detailView: (@MainActor () -> AnyView)? = nil) {
        self.detailView = detailView
        self.completion = completion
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
    func menuItems() -> [NSMenuItem]
    func settingsView() -> AnyView?
    var permissions: [ModulePermission] { get }
    func openSettings()
    func releaseMemory()
}

public extension XCastModule {
    func results(for query: String) -> [ModuleCommand] { [] }
    func launcherHighlights() -> [ModuleCommand] { [] }
    func menuItems() -> [NSMenuItem] { [] }
    func settingsView() -> AnyView? { nil }
    var permissions: [ModulePermission] { [] }
    func openSettings() { XCastHost.openSettings(id) }
    func releaseMemory() {}
}
