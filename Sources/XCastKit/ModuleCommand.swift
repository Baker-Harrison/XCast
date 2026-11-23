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
    public enum Dismissal: Sendable { case closesLauncher, keepsLauncherOpen }

    public var title: String
    public var symbol: String
    public var isDestructive: Bool
    public var dismissal: Dismissal
    public var shortcut: ModuleShortcut?
    public var showsOnHover: Bool
    public var run: @MainActor () -> String?

    public var keepsLauncherOpen: Bool { dismissal == .keepsLauncherOpen }

    public init(_ title: String, symbol: String, isDestructive: Bool = false, keepsLauncherOpen: Bool = false,
                shortcut: ModuleShortcut? = nil, showsOnHover: Bool = false,
                run: @escaping @MainActor () -> String?) {
        self.title = title
        self.symbol = symbol
        self.isDestructive = isDestructive
        self.dismissal = keepsLauncherOpen ? .keepsLauncherOpen : .closesLauncher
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

public struct CommandIcon {
    public enum Artwork: Equatable, Sendable {
        case fileIcon(path: String)
        case preview(path: String)
    }

    public var symbol: String
    public var color: Color
    public var artwork: Artwork?

    public static func symbol(_ name: String, _ color: Color) -> CommandIcon {
        CommandIcon(symbol: name, color: color, artwork: nil)
    }

    public static func fileIcon(_ path: String?, fallback symbol: String, _ color: Color) -> CommandIcon {
        CommandIcon(symbol: symbol, color: color, artwork: path.map { .fileIcon(path: $0) })
    }

    public static func preview(_ path: String, fallback symbol: String, _ color: Color) -> CommandIcon {
        CommandIcon(symbol: symbol, color: color, artwork: .preview(path: path))
    }

    public var previewPath: String? {
        if case .preview(let path) = artwork { return path }
        return nil
    }
}

public enum CommandDetail {
    case text(String)
    case view(@MainActor () -> AnyView)
}

public struct CommandPresentation {
    public enum Style {
        case row
        case metric(value: String, caption: String)
        case card(id: String, height: CGFloat, view: @MainActor (Bool) -> AnyView)
    }

    public var style: Style = .row
    public var accessory: String?
    public var badge: String?
    public var section: String?
    public var actionTitle: String?

    public init() {}
}

public struct ModuleCommand {
    public enum Action {
        case run(@MainActor () -> String?)
        case runInLauncher(@MainActor () -> String?)
        case list(title: String, placeholder: String, @MainActor () -> [ModuleCommand])
        case grid(title: String, placeholder: String, columns: Int, @MainActor () -> [ModuleCommand])
        case liveList(title: String, placeholder: String, live: ModuleLiveList, @MainActor () -> [ModuleCommand])
    }

    public var id: String
    public var title: String
    public var subtitle: String?
    public var icon: CommandIcon
    public var keywords: [String]
    public var action: Action
    public var extraActions: [ModuleAction] = []
    public var detail: CommandDetail?
    public var presentation = CommandPresentation()

    public init(id: String, title: String, subtitle: String? = nil, icon: CommandIcon, keywords: [String] = [],
                action: Action) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.keywords = keywords
        self.action = action
    }

    public func extraActions(_ actions: [ModuleAction]) -> ModuleCommand { with { $0.extraActions = actions } }
    public func detail(_ text: String?) -> ModuleCommand { with { $0.detail = text.map(CommandDetail.text) } }
    public func detailView(_ view: @escaping @MainActor () -> AnyView) -> ModuleCommand { with { $0.detail = .view(view) } }
    public func accessory(_ text: String?) -> ModuleCommand { with { $0.presentation.accessory = text } }
    public func badge(_ text: String?) -> ModuleCommand { with { $0.presentation.badge = text } }
    public func section(_ title: String?) -> ModuleCommand { with { $0.presentation.section = title } }
    public func actionTitle(_ title: String?) -> ModuleCommand { with { $0.presentation.actionTitle = title } }
    public func metric(value: String, caption: String) -> ModuleCommand {
        with { $0.presentation.style = .metric(value: value, caption: caption) }
    }
    public func card(id: String, height: CGFloat, view: @escaping @MainActor (Bool) -> AnyView) -> ModuleCommand {
        with { $0.presentation.style = .card(id: id, height: height, view: view) }
    }

    private func with(_ change: (inout ModuleCommand) -> Void) -> ModuleCommand {
        var copy = self
        change(&copy)
        return copy
    }
}
