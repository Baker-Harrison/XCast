import AppKit

@MainActor
final class PDFLibraryMenu: NSObject, NSMenuDelegate {
    private weak var module: PDFLibraryModule?

    init(module: PDFLibraryModule) { self.module = module }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let module else { return }
        guard module.settings.value.hasAccessed else {
            menu.addItem(makeItem("Show Recent PDFs…", action: #selector(showRecents)))
            return
        }
        let snapshot = module.store.searchSnapshot { [weak self, weak menu] in
            if let menu { self?.menuNeedsUpdate(menu) }
        }
        if !snapshot.studySets.isEmpty {
            menu.addItem(Self.header("Study Sets"))
            snapshot.studySets.forEach { menu.addItem(makeItem($0.name, action: #selector(openPaths(_:)), object: $0.paths)) }
            menu.addItem(.separator())
        }
        menu.addItem(Self.header("Recent PDFs"))
        let recents = snapshot.recents.prefix(10)
        if recents.isEmpty { menu.addItem(Self.header("None yet")) }
        recents.forEach { menu.addItem(makeItem($0.name, action: #selector(openPaths(_:)), object: [$0.path])) }
    }

    private static func header(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func makeItem(_ title: String, action: Selector, object: Any? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = object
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
