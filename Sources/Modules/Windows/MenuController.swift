import AppKit
import XCastKit

/// The "Window Snapping" submenu in XCast's menu bar menu: every command, Ignore <app> and Settings.
@MainActor
final class MenuController: NSObject, NSMenuDelegate {
    private var targetWindow: ManagedWindow?
    private var targetApp: NSRunningApplication?

    func makeMenuItem() -> NSMenuItem {
        let sub = NSMenu()
        sub.delegate = self
        sub.autoenablesItems = false
        let item = NSMenuItem(title: "Window Snapping", action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "rectangle.split.2x2.fill", accessibilityDescription: nil)
        item.submenu = sub
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        // Remember what was frontmost so commands act on that window (XCast's menu doesn't activate XCast).
        targetApp = NSWorkspace.shared.frontmostApplication
        targetWindow = WindowEngine.shared.focusedWindow(of: targetApp)
        rebuild(menu)
    }

    private func rebuild(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        let st = Store.shared
        if !Accessibility.trusted {
            let h = NSMenuItem(title: "Not Allowed to Control Your Windows", action: nil, keyEquivalent: "")
            h.isEnabled = false
            menu.addItem(h)
            add(menu, "Grant Accessibility Access…", "accessibility", #selector(openPermissions))
            menu.addItem(.separator())
        }
        var axis = Axis.horizontal
        if let f = targetWindow?.frame { axis = WindowEngine.axis(of: WindowEngine.shared.screen(containing: f)) }
        let hasWindow = targetWindow != nil && Accessibility.trusted
        let font = NSFont.menuFont(ofSize: 0)
        let para = NSMutableParagraphStyle()
        para.tabStops = [NSTextTab(textAlignment: .right, location: 185)]
        var lastWasDivider = true
        for c in st.commands(axis) where !c.isHiddenFeature {
            if c.kind == .divider {
                if !lastWasDivider { menu.addItem(.separator()); lastWasDivider = true }
                continue
            }
            guard c.inMenuBar else { continue }
            let item = NSMenuItem(title: c.name, action: #selector(runCommand(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = c.id.uuidString
            item.image = CommandIcon.image(for: c, axis: axis)
            item.isEnabled = hasWindow
            if c.shortcutEnabled, let sc = c.shortcut {
                // Shortcuts are drawn right-aligned in the title: as key equivalents they would only work while the menu is open.
                let s = NSMutableAttributedString(string: c.name + "\t", attributes: [.font: font, .paragraphStyle: para])
                s.append(NSAttributedString(string: sc.pillText, attributes: [.font: font, .paragraphStyle: para, .foregroundColor: NSColor.secondaryLabelColor]))
                item.attributedTitle = s
            }
            menu.addItem(item)
            lastWasDivider = false
        }
        if let last = menu.items.last, last.isSeparatorItem { menu.removeItem(last) }
        menu.addItem(.separator())

        if let app = targetApp, let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier {
            let name = app.localizedName ?? id
            let item = NSMenuItem(title: "Ignore “\(name)”", action: #selector(toggleIgnore(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = id
            item.state = st.ignoredApps.contains(id) ? .on : .off
            menu.addItem(item)
            menu.addItem(.separator())
        }
        add(menu, "Window Snapping Settings…", "gearshape", #selector(openSettings))
    }

    private func add(_ menu: NSMenu, _ title: String, _ symbol: String, _ sel: Selector) {
        let it = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        it.target = self
        it.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        menu.addItem(it)
    }

    @objc private func runCommand(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        let all = Store.shared.horizontalCommands + Store.shared.verticalCommands
        guard let c = all.first(where: { $0.id.uuidString == id }) else { return }
        if let failure = WindowEngine.shared.perform(c, on: targetWindow), failure != .ignored { NSSound.beep() }
    }

    @objc private func toggleIgnore(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        Store.shared.toggleIgnored(id)
    }

    @objc private func openSettings() { XCastHost.openSettings("windows") }
    @objc private func openPermissions() { XCastHost.openPermissions() }
}
