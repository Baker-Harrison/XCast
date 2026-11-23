import AppKit
import Foundation
import XCastKit

@MainActor
final class CaptureServices {
    let context: ModuleContext
    let settings: SettingsStore<CaptureSettings>
    let history: History
    let hotkeys: HotkeyManager
    let clipboard = CaptureClipboard()
    lazy var sound = CaptureSound { [weak self] in self?.config.playSounds ?? true }
    lazy var desktopIcons = DesktopIcons(services: self)
    lazy var screenCapture = ScreenCapture(services: self)
    lazy var quickAccess = QuickAccess(services: self)
    lazy var coordinator = Capture(services: self)
    lazy var recordingFlow = RecordingFlow(services: self)
    lazy var allInOne = AllInOne(services: self)
    lazy var annotator = Annotator(services: self)
    lazy var pins = PinManager(services: self)
    lazy var videoEditor = VideoEditor(services: self)
    lazy var historyWindow = HistoryWindow(services: self)

    var activeSelection: SelectionController?
    var activeScrolling: ScrollingCapture?
    var visibleWindowIDs: Set<CGWindowID> = []

    var config: CaptureSettings { settings.value }

    init(context: ModuleContext, historyDirectory: URL? = nil) {
        self.context = context
        let settings = SettingsStore(key: CaptureSettings.storeKey, defaults: CaptureSettings(),
                                     preferences: context.preferences, migrations: CaptureSettings.migrations)
        self.settings = settings
        let resolvedHistoryDir: URL
        if let historyDirectory {
            resolvedHistoryDir = historyDirectory
        } else if let override = ProcessInfo.processInfo.environment["XCAST_CAPTURE_HISTORY_DIR"] {
            resolvedHistoryDir = URL(fileURLWithPath: override, isDirectory: true)
        } else {
            resolvedHistoryDir = context.supportDirectory(named: "Capture/History")
        }
        self.history = History(directory: resolvedHistoryDir, historyDays: { settings.value.historyDays })
        self.hotkeys = HotkeyManager(preferences: context.preferences, useSystemShortcuts: { settings.value.useSystemShortcuts })
    }

    func showHUD(_ message: String, symbol: String = "checkmark.circle.fill") {
        context.host.showHUD(message, symbol: symbol)
    }

    func openSettings() {
        context.host.openSettings("capture")
    }

    func perform(_ action: HotkeyAction) {
        switch action {
        case .allInOne: allInOne.toggle()
        case .captureArea: coordinator.captureArea()
        case .capturePrevious: coordinator.capturePrevious()
        case .captureFullscreen: coordinator.captureFullscreen()
        case .captureWindow: coordinator.captureWindow()
        case .selfTimer: coordinator.selfTimer()
        case .scrolling: coordinator.scrollingCapture()
        case .ocr: coordinator.captureText()
        case .recordVideo: recordingFlow.toggle(gif: false)
        case .recordGIF: recordingFlow.toggle(gif: true)
        case .toggleDesktopIcons: desktopIcons.toggle()
        case .history: context.host.openWorkspace("capture")
        case .annotateClipboard: coordinator.annotateClipboard()
        case .pinClipboard: coordinator.pinClipboard()
        }
    }

    func performFromLauncher(_ action: HotkeyAction) {
        afterLauncher { [weak self] in self?.perform(action) }
    }

    func afterLauncher(_ work: @escaping @MainActor () -> Void) {
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            work()
        }
    }

    func recognizeText(_ image: CGImage) async -> String {
        await OCR.recognize(image, keepLineBreaks: config.ocrKeepLineBreaks, detectQR: config.ocrDetectQR)
    }

    func runCountdown(seconds: Int, on screen: NSScreen = NSScreen.under()) async -> Bool {
        let size: CGFloat = 160
        let rect = NSRect(x: screen.frame.midX - size / 2, y: screen.frame.midY - size / 2, width: size, height: size)
        let p = NSPanel.floating(frame: rect, level: .screenSaver, ignoresMouseEvents: true, isCaptureChrome: true)
        let fx = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        fx.material = .hudWindow
        fx.state = .active
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 32
        fx.layer?.masksToBounds = true
        let label = NSTextField(labelWithString: "")
        label.font = .monospacedDigitSystemFont(ofSize: 84, weight: .bold)
        label.textColor = .white
        label.alignment = .center
        label.frame = NSRect(x: 0, y: 25, width: size, height: 110)
        fx.addSubview(label)
        p.contentView = fx
        p.orderFrontRegardless()

        var cancelled = false
        let monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { cancelled = true }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { cancelled = true; return nil }
            return e
        }
        for i in stride(from: seconds, to: 0, by: -1) {
            if cancelled { break }
            label.stringValue = "\(i)"
            sound.pop()
            for _ in 0..<10 {
                if cancelled { break }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let local { NSEvent.removeMonitor(local) }
        p.orderOut(nil)
        try? await Task.sleep(nanoseconds: 80_000_000)
        return !cancelled
    }

    func stopAll() {
        recordingFlow.onStateChange = nil
        recordingFlow.cancel()
        activeScrolling?.cancel()
        activeSelection?.finish(nil)
        allInOne.close()
        quickAccess.closeAll()
        pins.closeAll()
        annotator.closeAll()
        videoEditor.closeAll()
        historyWindow.close()
        if desktopIcons.hidden { desktopIcons.show() }
        clipboard.resolvePromises()
        history.flushWrites()
    }
}
