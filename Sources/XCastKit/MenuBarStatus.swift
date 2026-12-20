import AppKit

public struct MenuBarStatus: Equatable {
    public enum Importance: Int, Comparable, Sendable {
        case info = 10, activity = 20, timer = 50, recording = 100
        public static func < (a: Importance, b: Importance) -> Bool { a.rawValue < b.rawValue }
    }

    public var symbol: String
    public var text: String?
    public var importance: Importance
    public var image: NSImage?

    public init(symbol: String, text: String? = nil, image: NSImage? = nil, importance: Importance) {
        self.symbol = symbol; self.text = text; self.image = image; self.importance = importance
    }

    public static func == (a: MenuBarStatus, b: MenuBarStatus) -> Bool {
        a.symbol == b.symbol && a.text == b.text && a.importance == b.importance && a.image === b.image
    }
}

public extension Notification.Name {
    static let xcastMenuBarVisibilityChanged = Notification.Name("XCastMenuBarVisibilityChanged")
}

@MainActor
private final class MenuActionBox: NSObject {
    let run: @MainActor () -> Void
    init(_ run: @escaping @MainActor () -> Void) { self.run = run }
    @objc func invoke(_ sender: Any?) { run() }
}

@MainActor
public extension NSMenu {
    @discardableResult
    func addAction(_ title: String, symbol: String? = nil, key: String = "",
                   state: Bool = false, enabled: Bool = true,
                   action: @escaping @MainActor () -> Void) -> NSMenuItem {
        let box = MenuActionBox(action)
        let item = NSMenuItem(title: title, action: #selector(MenuActionBox.invoke(_:)), keyEquivalent: key)
        item.target = box
        item.representedObject = box
        item.state = state ? .on : .off
        item.isEnabled = enabled
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        addItem(item)
        return item
    }

    @discardableResult
    func addLabel(_ title: String, bold: Bool = false, symbol: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        if bold {
            item.attributedTitle = NSAttributedString(
                string: title,
                attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.secondaryLabelColor]
            )
        }
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        addItem(item)
        return item
    }

    @discardableResult
    func addSubmenu(_ title: String, symbol: String? = nil, autoenablesItems: Bool = false,
                    configure: (NSMenu) -> Void) -> NSMenuItem {
        let sub = NSMenu()
        sub.autoenablesItems = autoenablesItems
        configure(sub)
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        item.submenu = sub
        addItem(item)
        return item
    }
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
