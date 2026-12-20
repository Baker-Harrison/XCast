import AppKit
import XCastKit

@MainActor
final class MenuController: NSObject, NSMenuDelegate {
    private let store: Store, engine: WindowEngine, context: ModuleContext, moduleID: String
    private var targetWindow: ManagedWindow?, targetApp: NSRunningApplication?

    init(store: Store, engine: WindowEngine, context: ModuleContext, moduleID: String) {
        self.store = store; self.engine = engine; self.context = context; self.moduleID = moduleID
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        targetApp = NSWorkspace.shared.frontmostApplication
        targetWindow = engine.focusedWindow(of: targetApp)
        menu.removeAllItems(); menu.autoenablesItems = false
        if !context.isGranted(.accessibility) {
            let h = NSMenuItem(title: "Not Allowed to Control Your Windows", action: nil, keyEquivalent: ""); h.isEnabled = false
            menu.addItem(h); addMenuItem(menu, "Grant Accessibility Access…", #selector(openPermissions), symbol: "accessibility"); menu.addItem(.separator())
        }
        let axis = targetWindow?.frame.map { WindowEngine.axis(of: engine.screen(containing: $0)) } ?? .horizontal
        let hasWindow = targetWindow != nil && context.isGranted(.accessibility)
        let font = NSFont.menuFont(ofSize: 0)
        let para = NSMutableParagraphStyle(); para.tabStops = [NSTextTab(textAlignment: .right, location: 185)]
        var lastWasDivider = true
        for c in store.commands(axis) where !c.isHiddenFeature {
            if c.kind == .divider { if !lastWasDivider { menu.addItem(.separator()); lastWasDivider = true }; continue }
            guard c.inMenuBar else { continue }
            let item = NSMenuItem(title: c.name, action: #selector(runCommand(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = c.id.uuidString; item.image = CommandIcon.image(for: c, axis: axis); item.isEnabled = hasWindow
            if c.shortcutEnabled, let sc = c.shortcut {
                let s = NSMutableAttributedString(string: c.name + "\t", attributes: [.font: font, .paragraphStyle: para])
                s.append(NSAttributedString(string: sc.pillText, attributes: [.font: font, .paragraphStyle: para, .foregroundColor: NSColor.secondaryLabelColor]))
                item.attributedTitle = s
            }
            menu.addItem(item); lastWasDivider = false
        }
        if let last = menu.items.last, last.isSeparatorItem { menu.removeItem(last) }
        menu.addItem(.separator())
        if let app = targetApp, let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier {
            let item = NSMenuItem(title: "Ignore “\(app.localizedName ?? id)”", action: #selector(toggleIgnore(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = id; item.state = store.ignoredApps.contains(id) ? .on : .off
            menu.addItem(item); menu.addItem(.separator())
        }
        addMenuItem(menu, "Window Snapping Settings…", #selector(openSettings), symbol: "gearshape")
    }

    @objc private func runCommand(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let c = store.value.allCommands.first(where: { $0.id.uuidString == id }) else { return }
        if let failure = engine.perform(c, on: targetWindow), failure != .ignored { NSSound.beep() }
    }
    @objc private func toggleIgnore(_ sender: NSMenuItem) { if let id = sender.representedObject as? String { store.toggleIgnored(id) } }
    @objc private func openSettings() { context.host.openSettings(moduleID) }
    @objc private func openPermissions() { context.host.openPermissions() }
}
