import AppKit
import XCastKit

@MainActor
final class SwitcherStatusMenu: NSObject, NSMenuDelegate {
    private unowned let module: SwitcherModule

    init(module: SwitcherModule) {
        self.module = module
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let show = addMenuItem(menu, "Show Window Switcher", #selector(showSwitcher), symbol: "macwindow.on.rectangle")
        show.isEnabled = module.context.isGranted(.accessibility)
        if let first = module.prefs.value.firstActiveShortcut {
            let hint = NSMenuItem(title: "Hold \(KeyCombo.modifierSymbols(first.holdFlags)) and press \(first.nextKey.display)", action: nil, keyEquivalent: "")
            hint.isEnabled = false
            menu.addItem(hint)
        }
        menu.addItem(.separator())
        if !module.context.isGranted(.accessibility) {
            addMenuItem(menu, "Allow Accessibility Access…", #selector(openPermissions), symbol: "exclamationmark.triangle")
        }
        addMenuItem(menu, "Window Switcher Settings…", #selector(openSettings), symbol: "gearshape")
    }

    @objc private func showSwitcher() { module.showSwitcherSoon(after: 0.1) }
    @objc private func openSettings() { module.context.host.openSettings(module.id) }
    @objc private func openPermissions() { module.context.host.openPermissions() }
}
