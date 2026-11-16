import AppKit
import SwiftUI

/// Icon shown next to a result.
enum ItemIcon: Equatable {
    /// The Finder icon of a file or app at this path.
    case file(String)
    /// An SF Symbol on a coloured rounded square.
    case symbol(String, Color)
    /// An emoji or short text.
    case text(String)
    /// A thumbnail of the file's contents (screenshots, recordings).
    case preview(String)
}

/// A keyboard shortcut for an action, e.g. ⌘⇧C.
struct KeyShortcut: Equatable {
    /// Lowercased character as reported by `charactersIgnoringModifiers`,
    /// or `"\r"` for Return, `"\u{7F}"` for Delete.
    var key: String
    var modifiers: NSEvent.ModifierFlags

    static func command(_ key: String) -> KeyShortcut { KeyShortcut(key: key, modifiers: .command) }
    static func commandShift(_ key: String) -> KeyShortcut { KeyShortcut(key: key, modifiers: [.command, .shift]) }
    static func control(_ key: String) -> KeyShortcut { KeyShortcut(key: key, modifiers: .control) }
    static func controlShift(_ key: String) -> KeyShortcut { KeyShortcut(key: key, modifiers: [.control, .shift]) }

    static let relevantModifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

    func matches(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(KeyShortcut.relevantModifiers)
        guard flags == modifiers else { return false }
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        return chars == key
    }

    var display: String {
        var s = ""
        if modifiers.contains(.control) { s += "⌃" }
        if modifiers.contains(.option) { s += "⌥" }
        if modifiers.contains(.shift) { s += "⇧" }
        if modifiers.contains(.command) { s += "⌘" }
        switch key {
        case "\r": s += "↵"
        case "\u{7F}", "\u{8}": s += "⌫"
        case " ": s += "Space"
        default: s += key.uppercased()
        }
        return s
    }
}

/// Something the user can do with a result.
struct ItemAction: Identifiable {
    let id = UUID()
    var title: String
    var symbol: String
    var shortcut: KeyShortcut?
    var isDestructive = false
    /// Shown as a button on a grid tile while the pointer is over it.
    var showsOnHover = false
    var handler: (LauncherViewModel) -> Void

    init(_ title: String, symbol: String, shortcut: KeyShortcut? = nil, isDestructive: Bool = false,
         showsOnHover: Bool = false, handler: @escaping (LauncherViewModel) -> Void) {
        self.title = title
        self.symbol = symbol
        self.shortcut = shortcut
        self.isDestructive = isDestructive
        self.showsOnHover = showsOnHover
        self.handler = handler
    }
}

/// Extra information shown in the detail pane (clipboard history, snippets).
struct ItemDetail {
    var text: String
    var isMonospaced = false
    var metadata: [(label: String, value: String)] = []
    /// A file whose contents are previewed above the text.
    var previewPath: String?
    var view: AnyView?
}

/// How a result row is drawn.
enum ItemStyle {
    case standard
    /// A large two-sided card: the expression on the left, the answer on the right.
    case calculation(expression: String, expressionCaption: String, resultCaption: String)
    /// A large card with one headline value (CPU 23%, Battery 81%…).
    case metric(value: String, caption: String, symbol: String, color: Color)
}

/// A row in the launcher list.
struct ResultItem: Identifiable {
    let id: String
    var title: String
    var subtitle: String?
    var icon: ItemIcon
    var accessory: String?
    /// Additional strings the item should be findable by.
    var keywords: [String] = []
    var detail: ItemDetail?
    var style: ItemStyle = .standard
    /// The first action runs on ↵, the second on ⌘↵.
    var actions: [ItemAction]
    /// Short label over a grid tile's preview ("GIF", "VIDEO").
    var badge: String?
    /// Heading for grouping in module lists and grids.
    var section: String?
    /// The file this item stands for: dragged out of the launcher and shown by Quick Look (Space).
    var filePath: String?

    init(id: String, title: String, subtitle: String? = nil, icon: ItemIcon, accessory: String? = nil,
         keywords: [String] = [], detail: ItemDetail? = nil, actions: [ItemAction]) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.accessory = accessory
        self.keywords = keywords
        self.detail = detail
        self.actions = actions
    }
}

/// How a screen lays out its results.
enum ResultLayout: Equatable {
    case list
    /// Tiles with large previews, `columns` across.
    case grid(columns: Int)
}

struct ResultSection: Identifiable {
    let id: String
    var title: String?
    var items: [ResultItem]
}

/// A short message shown in the launcher footer.
struct Toast: Equatable {
    enum Style { case success, failure, info }
    var id = UUID()
    var message: String
    var style: Style
}
