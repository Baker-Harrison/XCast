import AppKit

@MainActor
final class AgentsMenuFiller: NSObject, NSMenuDelegate {
    weak var module: AgentsModule?

    init(module: AgentsModule) { self.module = module }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let module else { return }
        menu.addItem(item("New Thread…", #selector(openDeck)))
        let urgent = module.currentStore.ordered().filter { $0.0 <= .working }
        for (group, threads) in urgent {
            menu.addItem(.separator())
            let header = NSMenuItem(title: group.title, action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for thread in threads.prefix(6) {
                let entry = item(thread.title, #selector(openThread(_:)))
                entry.representedObject = thread.id
                menu.addItem(entry)
            }
        }
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func openDeck() { module?.showDeck() }
    @objc private func openThread(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        module?.showThread(id)
    }
}
