import AppKit
import XCastKit

@MainActor
final class SwitcherStatusMenu: NSObject, NSMenuDelegate {
    private unowned let module: SwitcherModule

    init(module: SwitcherModule) {
        self.module = module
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

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let show = add(menu, "Show Window Switcher", #selector(showSwitcher), symbol: "macwindow.on.rectangle")
        show.isEnabled = module.context.isGranted(.accessibility)
        if let first = module.prefs.value.firstActiveShortcut {
            let hint = NSMenuItem(title: "Hold \(KeyCombo.modifierSymbols(first.holdFlags)) and press \(first.nextKey.display)", action: nil, keyEquivalent: "")
            hint.isEnabled = false
            menu.addItem(hint)
        }
        menu.addItem(.separator())
        if !module.context.isGranted(.accessibility) {
            add(menu, "Allow Accessibility Access…", #selector(openPermissions), symbol: "exclamationmark.triangle")
        }
        add(menu, "Window Switcher Settings…", #selector(openSettings), symbol: "gearshape")
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "", symbol: String? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        if let symbol { i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        menu.addItem(i)
        return i
    }

    @objc private func showSwitcher() { module.showSwitcherSoon(after: 0.1) }
    @objc private func openSettings() { module.context.host.openSettings(module.id) }
    @objc private func openPermissions() { module.context.host.openPermissions() }
}
