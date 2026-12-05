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

    var activeSelection: SelectionController?
    var activeScrolling: ScrollingCapture?
    var visibleWindowIDs: Set<CGWindowID> = []

    var config: CaptureSettings { settings.value }

    init(context: ModuleContext, historyDirectory: URL? = nil) {
        self.context = context
        let settings = SettingsStore(key: CaptureSettings.storeKey, defaults: CaptureSettings(),
                                     preferences: context.preferences, migrations: CaptureSettings.migrations)
        self.settings = settings
        let resolvedHistoryDir = historyDirectory
            ?? ProcessInfo.processInfo.environment["XCAST_CAPTURE_HISTORY_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? context.supportDirectory(named: "Capture/History")
        self.history = History(directory: resolvedHistoryDir, historyDays: { settings.value.historyDays })
        self.hotkeys = HotkeyManager(preferences: context.preferences, useSystemShortcuts: { settings.value.useSystemShortcuts })
    }

    func showHUD(_ message: String, symbol: String = "checkmark.circle.fill") {
        context.host.showHUD(message, symbol: symbol)
    }

    func openSettings() { context.host.openSettings("capture") }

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

    func open(_ item: CaptureItem) {
        switch item.kind {
        case .image: if let img = history.image(item) { annotator.open(image: img, item: item) }
        case .video: videoEditor.open(item)
        case .gif: NSWorkspace.shared.open(history.shareURL(item))
        }
    }

    @discardableResult
    func copy(_ item: CaptureItem, hud: Bool = false) -> String {
        if item.kind == .image, let img = history.image(item) {
            clipboard.copy(img)
        } else {
            clipboard.copyFile(history.shareURL(item))
        }
        if hud { showHUD("Copied") }
        return "Copied"
    }

    func pin(_ item: CaptureItem) {
        if let img = history.image(item) { pins.pin(img, scale: CGFloat(item.scale)) }
    }

    func ocr(_ item: CaptureItem) {
        guard let img = history.image(item) else { return }
        Task { @MainActor in
            let text = await recognizeText(img)
            if text.isEmpty {
                showHUD("No text found", symbol: "text.magnifyingglass")
            } else {
                clipboard.copyText(text)
                showHUD("Copied text", symbol: "text.viewfinder")
            }
        }
    }

    func reveal(_ item: CaptureItem) {
        NSWorkspace.shared.activateFileViewerSelecting([history.shareURL(item)])
    }

    func trash(_ item: CaptureItem) {
        if let saved = item.savedURL, FileManager.default.fileExists(atPath: saved.path) {
            try? FileManager.default.trashItem(at: saved, resultingItemURL: nil)
        }
        history.delete(item)
    }

    @discardableResult
    func exportCopy(of item: CaptureItem, to dir: URL? = nil) -> URL? {
        let src = history.url(item)
        let targetDir = dir ?? config.saveDirectoryURL
        try? FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
        let dest = FileNamer.unique(dir: targetDir, base: FileNamer.name(prefix: config.filePrefix), ext: src.pathExtension)
        guard (try? FileManager.default.copyItem(at: src, to: dest)) != nil else { return nil }
        var updated = item
        updated.savedPath = dest.path
        history.update(updated)
        return dest
    }

    func runCountdown(seconds: Int, on screen: NSScreen? = NSScreen.under()) async -> Bool {
        guard let screen else { return true }
        let size: CGFloat = 160
        let rect = NSRect(x: screen.frame.midX - size / 2, y: screen.frame.midY - size / 2, width: size, height: size)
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
        let p = NSPanel.floating(frame: rect, content: fx, level: .screenSaver, ignoresMouseEvents: true, isCaptureChrome: true)
        p.orderFrontRegardless()

        var cancelled = false
        let monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { if $0.keyCode == 53 { cancelled = true } }
        let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown) {
            if $0.keyCode == 53 { cancelled = true; return nil }
            return $0
        }
        for i in stride(from: seconds, to: 0, by: -1) {
            if cancelled { break }
            label.stringValue = "\(i)"
            sound.pop()
            for _ in 0..<10 {
                if cancelled { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let local { NSEvent.removeMonitor(local) }
        p.orderOut(nil)
        try? await Task.sleep(for: .milliseconds(80))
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
        if desktopIcons.hidden { desktopIcons.show() }
        clipboard.resolvePromises()
        history.flushWrites()
    }
}
