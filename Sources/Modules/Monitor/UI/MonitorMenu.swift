import AppKit
import Combine
import SwiftUI
import XCastKit

@MainActor
final class MenuController: NSObject, NSMenuDelegate {
    weak var module: MonitorModule?

    func menuNeedsUpdate(_ menu: NSMenu) {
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
        addMenuItem(menu, "Show Dashboard", #selector(showDashboard), symbol: "gauge.with.dots.needle.67percent")
        let toggle = addMenuItem(menu, "Show Stats in Menu Bar", #selector(toggleStatusItem))
        toggle.state = module.isStatusItemVisible ? .on : .off
        addMenuItem(menu, "Open Activity Monitor", #selector(openActivityMonitor), symbol: "waveform.path.ecg")
        menu.addItem(.separator())
        addMenuItem(menu, "System Monitor Settings…", #selector(openSettings))
    }

    @objc private func showDashboard() { module?.showDashboard() }
    @objc private func toggleStatusItem() {
        guard let module else { return }
        module.setStatusItemVisible(!module.isStatusItemVisible)
    }
    @objc private func openActivityMonitor() { module?.services.openActivityMonitor() }
    @objc private func openSettings() { module?.services.openSettings() }
}
