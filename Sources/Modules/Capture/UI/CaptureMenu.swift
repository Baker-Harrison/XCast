import AppKit
import XCastKit

@MainActor
final class CaptureMenu: NSObject, NSMenuDelegate {
    unowned let services: CaptureServices

    init(services: CaptureServices) {
        self.services = services
    }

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
            menu.addItem(item(paused ? "Resume Recording" : "Pause Recording", paused ? "play.circle" : "pause.circle") {
                flow.togglePause()
            })
            menu.addItem(.separator())
        }
        menu.addItem(item("All-In-One", "square.grid.2x2", action: .allInOne))
        menu.addItem(.separator())
        menu.addItem(item("Capture Area", "rectangle.dashed", action: .captureArea))
        menu.addItem(item("Capture Previous Area", "arrow.clockwise.square", action: .capturePrevious))
        menu.addItem(item("Capture Fullscreen", "display", action: .captureFullscreen))
        menu.addItem(item("Capture Window", "macwindow", action: .captureWindow))
        menu.addItem(item("Self-Timer", "timer", action: .selfTimer))
        let timerMenu = NSMenuItem(title: "Self-Timer Delay", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for s in [3, 5, 10] {
            sub.addItem(ClosureMenuItem(title: "\(s) seconds") { [weak self] in self?.services.coordinator.selfTimer(seconds: s) })
        }
        timerMenu.submenu = sub
        timerMenu.image = NSImage(systemSymbolName: "timer.circle", accessibilityDescription: nil)
        menu.addItem(timerMenu)
        menu.addItem(item("Scrolling Capture", "arrow.up.and.down.text.horizontal", action: .scrolling))
        menu.addItem(item("Capture Text (OCR)", "text.viewfinder", action: .ocr))
        menu.addItem(.separator())
        menu.addItem(item(flow.isActive ? "Stop Recording" : "Record Screen", "record.circle", action: .recordVideo))
        menu.addItem(item("Record GIF", "photo.stack", action: .recordGIF))
        menu.addItem(.separator())
        menu.addItem(item("Open Image in Annotator…", "pencil.and.outline") { [weak self] in self?.services.coordinator.openImageFile() })
        menu.addItem(item("Annotate Clipboard Image", "doc.on.clipboard", action: .annotateClipboard))
        menu.addItem(item("Pin Clipboard Image", "pin", action: .pinClipboard))
        if !services.pins.all.isEmpty {
            menu.addItem(item("Unlock Pinned Images", "lock.open") { [weak self] in self?.services.pins.unlockAll() })
            menu.addItem(item("Close All Pinned Images", "pin.slash") { [weak self] in self?.services.pins.closeAll() })
        }
        menu.addItem(item(services.desktopIcons.hidden ? "Show Desktop Icons" : "Hide Desktop Icons", "eye.slash", action: .toggleDesktopIcons))
        menu.addItem(item("Capture History", "clock.arrow.circlepath", action: .history))
        menu.addItem(.separator())
        menu.addItem(item("Capture Settings…", "gearshape") { [weak self] in self?.services.openSettings() })
    }

    private func item(_ title: String, _ symbol: String?, action: HotkeyAction? = nil, _ block: (() -> Void)? = nil) -> NSMenuItem {
        let i = ClosureMenuItem(title: title) { [weak self] in
            if let block { block() } else if let action { self?.services.perform(action) }
        }
        if let symbol { i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        if let action, let hk = services.hotkeys.hotkey(for: action), let ch = KeyNames.character(for: Int(hk.keyCode), asciiLayout: true), ch.count == 1 {
            i.keyEquivalent = ch.lowercased()
            i.keyEquivalentModifierMask = hk.modifierFlags
        }
        return i
    }
}

@MainActor
final class RecordingStatus: NSObject {
    unowned let services: CaptureServices
    private var timer: Timer?

    init(services: CaptureServices) {
        self.services = services
    }

    func refresh() {
        guard services.recordingFlow.isRecording else { teardown(); return }
        publish()
        guard timer == nil else { return }
        timer = MainThread.repeating(every: 1, tolerance: 0.2) { [weak self] in self?.tick() }
    }

    func teardown() {
        timer?.invalidate()
        timer = nil
        services.context.host.setMenuBarStatus(nil, for: "capture")
    }

    private func tick() {
        guard services.recordingFlow.isRecording else { teardown(); return }
        publish()
    }

    private func publish() {
        let flow = services.recordingFlow
        let paused = flow.ui.phase == .paused
        services.context.host.setMenuBarStatus(
            MenuBarStatus(symbol: paused ? "pause.circle.fill" : "record.circle.fill",
                          text: services.config.recStatusItem ? flow.elapsedString : nil,
                          importance: .recording),
            for: "capture")
    }
}
