import AppKit

@MainActor
final class PDFLibraryMenu: NSObject, NSMenuDelegate {
    private weak var module: PDFLibraryModule?

    init(module: PDFLibraryModule) { self.module = module }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let module else { return }
        guard module.settings.value.hasAccessed else {
            let item = NSMenuItem(title: "Show Recent PDFs…", action: #selector(showRecents), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
            return
        }
        let snapshot = module.store.snapshot()
        if !snapshot.studySets.isEmpty {
            menu.addItem(Self.header("Study Sets"))
            for set in snapshot.studySets { menu.addItem(item(set.name, paths: set.paths)) }
            menu.addItem(.separator())
        }
        menu.addItem(Self.header("Recent PDFs"))
        let recents = snapshot.recents.prefix(10)
        if recents.isEmpty { menu.addItem(Self.header("None yet")) }
        for pdf in recents { menu.addItem(item(pdf.name, paths: [pdf.path])) }
    }

    private static func header(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func item(_ title: String, paths: [String]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(openPaths(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = paths
        return item
    }

    @objc private func showRecents() {
        module?.markAccessed()
        module?.context.host.showLauncher()
    }

    @objc private func openPaths(_ sender: NSMenuItem) {
        guard let paths = sender.representedObject as? [String] else { return }
        _ = module?.open(paths)
    }
}
