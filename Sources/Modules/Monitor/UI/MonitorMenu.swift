import AppKit
import XCastKit

@MainActor
final class MenuController: NSObject, NSMenuDelegate {
    weak var module: MonitorModule?

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let module else { menu.addLabel("Turned off"); return }
        if let summary = module.menuSummary() { menu.addLabel(summary); menu.addItem(.separator()) }
        menu.addAction("Show Dashboard", symbol: "gauge.with.dots.needle.67percent") { [weak module] in module?.showDashboard() }
        menu.addAction("Show Stats in Menu Bar", state: module.isStatusItemVisible) { [weak module] in
            if let module { module.setStatusItemVisible(!module.isStatusItemVisible) }
        }
        menu.addAction("Open Activity Monitor", symbol: "waveform.path.ecg") { [weak module] in module?.services.openActivityMonitor() }
        menu.addItem(.separator())
        menu.addAction("System Monitor Settings…") { [weak module] in module?.services.openSettings() }
    }
}
