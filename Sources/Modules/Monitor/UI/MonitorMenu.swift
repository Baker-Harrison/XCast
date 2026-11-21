import AppKit
import Combine
import SwiftUI
import XCastKit

@MainActor
final class MenuController: NSObject, NSMenuDelegate {
    weak var module: MonitorModule?

    func makeItem(title: String, symbol: String) -> NSMenuItem {
        let sub = NSMenu()
        sub.delegate = self
        sub.autoenablesItems = false
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        item.submenu = sub
        build(sub)
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        build(menu)
    }

    private func build(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let module else {
            let off = NSMenuItem(title: "Turned off", action: nil, keyEquivalent: "")
            off.isEnabled = false
            menu.addItem(off)
            return
        }
        if let summary = module.menuSummary() {
            let info = NSMenuItem(title: summary, action: nil, keyEquivalent: "")
            info.isEnabled = false
            menu.addItem(info)
            menu.addItem(.separator())
        }
        add(menu, "Show Dashboard", #selector(showDashboard), symbol: "gauge.with.dots.needle.67percent")
        let toggle = add(menu, "Show Stats in Menu Bar", #selector(toggleStatusItem))
        toggle.state = module.isStatusItemVisible ? .on : .off
        add(menu, "Open Activity Monitor", #selector(openActivityMonitor), symbol: "waveform.path.ecg")
        menu.addItem(.separator())
        add(menu, "System Monitor Settings…", #selector(openSettings))
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, symbol: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        menu.addItem(item)
        return item
    }

    @objc private func showDashboard() { module?.showDashboard() }
    @objc private func toggleStatusItem() {
        guard let module else { return }
        module.setStatusItemVisible(!module.isStatusItemVisible)
    }
    @objc private func openActivityMonitor() { module?.services.openActivityMonitor() }
    @objc private func openSettings() { module?.services.openSettings() }
}
