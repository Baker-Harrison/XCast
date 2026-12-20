import AppKit

public struct MenuBarStatus: Equatable {
    public enum Importance: Int, Comparable, Sendable {
        case info = 10
        case activity = 20
        case timer = 50
        case recording = 100

        public static func < (a: Importance, b: Importance) -> Bool { a.rawValue < b.rawValue }
    }

    public var symbol: String
    public var text: String?
    public var importance: Importance
    public var image: NSImage?

    public init(symbol: String, text: String? = nil, image: NSImage? = nil, importance: Importance) {
        self.symbol = symbol
        self.text = text
        self.image = image
        self.importance = importance
    }

    public static func == (a: MenuBarStatus, b: MenuBarStatus) -> Bool {
        a.symbol == b.symbol && a.text == b.text && a.importance == b.importance && a.image === b.image
    }
}

public extension Notification.Name {
    static let xcastMenuBarVisibilityChanged = Notification.Name("XCastMenuBarVisibilityChanged")
}

@MainActor
public extension NSMenuDelegate {
    @discardableResult
    func addMenuItem(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "",
                     object: Any? = nil, state: Bool = false, symbol: String? = nil, enabled: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.representedObject = object
        item.state = state ? .on : .off
        item.isEnabled = enabled
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        menu.addItem(item)
        return item
    }
}
