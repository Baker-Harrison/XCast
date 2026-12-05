import AppKit
import XCastKit

@MainActor
final class CaptureMenu: NSObject, NSMenuDelegate {
    unowned let services: CaptureServices

    init(services: CaptureServices) { self.services = services }

    func makeEmbeddedMenuItem() -> NSMenuItem {
        let sub = NSMenu()
        sub.delegate = self
        sub.addItem(NSMenuItem(title: "Capture", action: nil, keyEquivalent: ""))
        let item = NSMenuItem(title: "Capture", action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: nil)
        item.submenu = sub
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let flow = services.recordingFlow
        if flow.isRecording {
            let paused = flow.ui.phase == .paused
            menu.addItem(item("Stop Recording (\(flow.elapsedString))", "stop.circle.fill") { Task { await flow.stop() } })
            menu.addItem(item(paused ? "Resume Recording" : "Pause Recording", paused ? "play.circle" : "pause.circle") { flow.togglePause() })
            menu.addItem(.separator())
        }
        menu.addItem(item(action: .allInOne))
        menu.addItem(.separator())
        for a: HotkeyAction in [.captureArea, .capturePrevious, .captureFullscreen, .captureWindow, .selfTimer] {
            menu.addItem(item(action: a))
        }
        let timerMenu = NSMenuItem(title: "Self-Timer Delay", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for s in [3, 5, 10] {
            sub.addItem(ClosureMenuItem(title: "\(s) seconds") { [weak self] in self?.services.coordinator.selfTimer(seconds: s) })
        }
        timerMenu.submenu = sub
        timerMenu.image = NSImage(systemSymbolName: "timer.circle", accessibilityDescription: nil)
        menu.addItem(timerMenu)
        menu.addItem(item(action: .scrolling))
        menu.addItem(item(action: .ocr))
        menu.addItem(.separator())
        menu.addItem(item(flow.isActive ? "Stop Recording" : nil, action: .recordVideo))
        menu.addItem(item(action: .recordGIF))
        menu.addItem(.separator())
        menu.addItem(item("Open Image in Annotator…", "pencil.and.outline") { [weak self] in self?.services.coordinator.openImageFile() })
        menu.addItem(item(action: .annotateClipboard))
        menu.addItem(item(action: .pinClipboard))
        if !services.pins.all.isEmpty {
            menu.addItem(item("Unlock Pinned Images", "lock.open") { [weak self] in self?.services.pins.unlockAll() })
            menu.addItem(item("Close All Pinned Images", "pin.slash") { [weak self] in self?.services.pins.closeAll() })
        }
        menu.addItem(item(services.desktopIcons.hidden ? "Show Desktop Icons" : "Hide Desktop Icons", action: .toggleDesktopIcons))
        menu.addItem(item("Capture History", action: .history))
        menu.addItem(.separator())
        menu.addItem(item("Capture Settings…", "gearshape") { [weak self] in self?.services.openSettings() })
    }

    private func item(_ title: String? = nil, _ symbol: String? = nil, action: HotkeyAction? = nil, _ block: (() -> Void)? = nil) -> NSMenuItem {
        let i = ClosureMenuItem(title: title ?? action?.title ?? "") { [weak self] in
            if let block { block() } else if let action { self?.services.perform(action) }
        }
        if let sym = symbol ?? action?.symbol { i.image = NSImage(systemSymbolName: sym, accessibilityDescription: nil) }
        if let action, let hk = services.hotkeys.hotkey(for: action),
           let ch = KeyNames.character(for: Int(hk.keyCode), asciiLayout: true), ch.count == 1 {
            i.keyEquivalent = ch.lowercased()
            i.keyEquivalentModifierMask = hk.modifierFlags
        }
        return i
    }
}
