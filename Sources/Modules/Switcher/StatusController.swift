import AppKit
import XCastKit

/// The Window Switcher menu: a submenu in XCast's menu bar menu, and optionally its own menu bar icon.
@MainActor
final class StatusController: NSObject, NSMenuDelegate {
    private var item: NSStatusItem?
    private let menu = NSMenu()

    override init() {
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        refresh()
    }

    func makeEmbeddedMenuItem() -> NSMenuItem {
        let sub = NSMenu()
        sub.delegate = self
        sub.autoenablesItems = false
        let item = NSMenuItem(title: "Window Switcher", action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "macwindow.on.rectangle", accessibilityDescription: nil)
        item.submenu = sub
        return item
    }

    func teardown() {
        if let item { NSStatusBar.system.removeStatusItem(item) }
        item = nil
    }

    /// Shows or hides the separate icon according to `Settings.menubarIcon`.
    func refresh() {
        guard let symbol = Preferences.shared.s.menubarIcon.symbol else { teardown(); return }
        if item == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.menu = menu
            self.item = item
        }
        let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "Window Switcher")
        img?.isTemplate = true
        item?.button?.image = img
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let embedded = menu !== self.menu
        let show = add(menu, "Show Window Switcher", #selector(showSwitcher), symbol: "macwindow.on.rectangle")
        show.isEnabled = AX.isTrusted
        if let first = Preferences.shared.s.shortcuts.first(where: { $0.enabled && $0.nextKey.isSet }) {
            let hint = NSMenuItem(title: "Hold \(KeyCombo.modifierSymbols(first.holdFlags)) and press \(first.nextKey.display)", action: nil, keyEquivalent: "")
            hint.isEnabled = false
            menu.addItem(hint)
        }
        menu.addItem(.separator())
        if !AX.isTrusted {
            add(menu, "Allow Accessibility Access…", #selector(openPermissions), symbol: "exclamationmark.triangle")
        }
        add(menu, "Window Switcher Settings…", #selector(openSettings), key: embedded ? "" : ",", symbol: "gearshape")
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "", symbol: String? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        if let symbol { i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        menu.addItem(i)
        return i
    }

    @objc private func showSwitcher() {
        // Let the menu finish closing first, so the switcher isn't dismissed by its click.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            MainActor.assumeIsolated { Switcher.shared.showFromMenu() }
        }
    }

    @objc private func openSettings() { XCastHost.openSettings("switcher") }
    @objc private func openPermissions() { XCastHost.openPermissions() }
}
