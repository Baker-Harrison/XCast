import XCastKit
import AppKit
import SwiftUI

enum ItemIcon: Equatable {
    case file(String)
    case symbol(String, Color)
    case text(String)
    case preview(String)
}

struct KeyShortcut: Equatable {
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
        var s = modifiers.symbols()
        switch key {
        case "\r": s += "↵"
        case "\u{7F}", "\u{8}": s += "⌫"
        case " ": s += "Space"
        default: s += key.uppercased()
        }
        return s
    }
}

struct ItemAction: Identifiable {
    let id = UUID()
    var title: String
    var symbol: String
    var shortcut: KeyShortcut?
    var isDestructive = false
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

struct ItemDetail {
    var text: String
    var isMonospaced = false
    var metadata: [(label: String, value: String)] = []
    var previewPath: String?
    var view: AnyView?
}

enum ItemStyle: Equatable {
    case standard
    case calculation(expression: String, expressionCaption: String, resultCaption: String)
    case metric(value: String, caption: String, symbol: String, color: Color)
    case card(id: String, height: CGFloat, view: @MainActor (Bool) -> AnyView)

    static func == (lhs: ItemStyle, rhs: ItemStyle) -> Bool {
        switch (lhs, rhs) {
        case (.standard, .standard):
            return true
        case let (.calculation(a, b, c), .calculation(d, e, f)):
            return a == d && b == e && c == f
        case let (.metric(a, b, c, d), .metric(e, f, g, h)):
            return a == e && b == f && c == g && d == h
        case let (.card(a, b, _), .card(c, d, _)):
            return a == c && b == d
        default:
            return false
        }
    }
}

struct ResultItem: Identifiable {
    let id: String
    var title: String
    var subtitle: String?
    var icon: ItemIcon
    var accessory: String?
    var keywords: [String] = []
    var detail: ItemDetail?
    var style: ItemStyle = .standard
    var actions: [ItemAction]
    var badge: String?
    var section: String?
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

enum ResultLayout: Equatable {
    case list
    case grid(columns: Int)
}

struct ResultSection: Identifiable {
    let id: String
    var title: String?
    var items: [ResultItem]
}

struct Toast: Equatable {
    enum Style { case success, failure, info }
    var id = UUID()
    var message: String
    var style: Style
}
