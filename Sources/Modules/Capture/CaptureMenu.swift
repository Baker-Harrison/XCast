import AppKit
import XCastKit

/// Capture's submenu in XCast's menu bar menu (the standalone app's status menu, minus Quit).
@MainActor
final class CaptureMenu: NSObject, NSMenuDelegate {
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
        let flow = RecordingFlow.shared
        if flow.isRecording {
            let paused = flow.ui.phase == .paused
            menu.addItem(item("Stop Recording (\(flow.elapsedString))", "stop.circle.fill") { Task { await RecordingFlow.shared.stop() } })
            menu.addItem(item(paused ? "Resume Recording" : "Pause Recording", paused ? "play.circle" : "pause.circle") {
                RecordingFlow.shared.togglePause()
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
            sub.addItem(ClosureMenuItem(title: "\(s) seconds") { Capture.shared.selfTimer(seconds: s) })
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
        menu.addItem(item("Open Image in Annotator…", "pencil.and.outline") { Capture.shared.openImageFile() })
        menu.addItem(item("Annotate Clipboard Image", "doc.on.clipboard", action: .annotateClipboard))
        menu.addItem(item("Pin Clipboard Image", "pin", action: .pinClipboard))
        if !PinWindow.all.isEmpty {
            menu.addItem(item("Unlock Pinned Images", "lock.open") { PinWindow.unlockAll() })
            menu.addItem(item("Close All Pinned Images", "pin.slash") { PinWindow.all.forEach { $0.closePin() } })
        }
        menu.addItem(item(DesktopIcons.shared.hidden ? "Show Desktop Icons" : "Hide Desktop Icons", "eye.slash", action: .toggleDesktopIcons))
        menu.addItem(item("Capture History", "clock.arrow.circlepath", action: .history))
        menu.addItem(.separator())
        menu.addItem(item("Capture Settings…", "gearshape") { XCastHost.openSettings("capture") })
    }

    private func item(_ title: String, _ symbol: String?, action: HotkeyAction? = nil, _ block: (() -> Void)? = nil) -> NSMenuItem {
        let i = ClosureMenuItem(title: title) {
            if let block { block() } else if let action { CaptureActions.perform(action) }
        }
        if let symbol { i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        if let action, let hk = HotkeyManager.shared.hotkey(for: action), let ch = Hotkey.character(hk.keyCode), ch.count == 1 {
            i.keyEquivalent = ch.lowercased()
            i.keyEquivalentModifierMask = hk.cocoaModifiers
        }
        return i
    }
}

/// Shows a running recording in XCast's menu bar item: red, with the elapsed time.
/// Stopping it is the first item in XCast's menu.
@MainActor
final class RecordingStatus: NSObject {
    private var timer: Timer?

    func refresh() {
        guard RecordingFlow.shared.isRecording else { teardown(); return }
        publish()
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func teardown() {
        timer?.invalidate()
        timer = nil
        XCastHost.setMenuBarStatus("capture", nil)
    }

    @objc private func tick() {
        guard RecordingFlow.shared.isRecording else { teardown(); return }
        publish()
    }

    private func publish() {
        let flow = RecordingFlow.shared
        let paused = flow.ui.phase == .paused
        XCastHost.setMenuBarStatus("capture", MenuBarStatus(symbol: paused ? "pause.circle.fill" : "record.circle.fill",
                                                            text: Prefs.recStatusItem ? flow.elapsedString : nil,
                                                            importance: .recording))
    }
}
