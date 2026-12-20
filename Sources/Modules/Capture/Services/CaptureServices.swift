import AppKit
import CoreMedia
import Foundation
import XCastKit

@MainActor
final class CaptureServices {
    let context: ModuleContext, settings: SettingsStore<CaptureSettings>, history: History, hotkeys: HotkeyManager, clipboard: CaptureClipboard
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
    var activeSelection: SelectionController?, activeScrolling: ScrollingCapture?, visibleWindowIDs: Set<CGWindowID> = []
    var config: CaptureSettings { settings.value }

    init(context: ModuleContext, historyDirectory: URL? = nil) {
        self.context = context
        clipboard = CaptureClipboard(isolated: !context.preferences.isStandard)
        let settings = SettingsStore(key: CaptureSettings.storeKey, defaults: CaptureSettings(), preferences: context.preferences, migrations: CaptureSettings.migrations)
        self.settings = settings
        let dir = historyDirectory ?? ProcessInfo.processInfo.environment["XCAST_CAPTURE_HISTORY_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) } ?? context.supportDirectory(named: "Capture/History")
        history = History(directory: dir, historyDays: { settings.value.historyDays })
        hotkeys = HotkeyManager(preferences: context.preferences, useSystemShortcuts: { settings.value.useSystemShortcuts })
    }

    func showHUD(_ message: String, symbol: String = "checkmark.circle.fill") { context.host.showHUD(message, symbol: symbol) }
    func openSettings() { context.host.openSettings("capture") }
    func performFromLauncher(_ action: HotkeyAction) { afterLauncher { [weak self] in self?.perform(action) } }
    private var launchGeneration = 0
    func afterLauncher(_ work: @escaping @MainActor () -> Void) {
        let token = launchGeneration
        MainThread.after(0.25) { [weak self] in
            guard self?.launchGeneration == token else { return }
            work()
        }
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

    func recognizeAndCopy(_ image: CGImage, showPreview: Bool = false) async {
        let text = await OCR.recognize(image, keepLineBreaks: config.ocrKeepLineBreaks, detectQR: config.ocrDetectQR)
        guard !text.isEmpty else { showHUD("No text found", symbol: "text.magnifyingglass"); return }
        clipboard.copyText(text)
        if showPreview { sound.pop(); showHUD("Copied text: \((text.count > 60 ? String(text.prefix(60)) + "…" : text).replacingOccurrences(of: "\n", with: " "))", symbol: "text.viewfinder") }
        else { showHUD("Copied text", symbol: "text.viewfinder") }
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
        if item.kind == .image, let img = history.image(item) { clipboard.copy(img) } else { clipboard.copyFile(history.shareURL(item)) }
        if hud { showHUD("Copied") }; return "Copied"
    }

    func pin(_ item: CaptureItem) { if let img = history.image(item) { pins.pin(img, scale: CGFloat(item.scale)) } }
    func ocr(_ item: CaptureItem) { guard let img = history.image(item) else { return }; Task { await recognizeAndCopy(img) } }
    func reveal(_ item: CaptureItem) { NSWorkspace.shared.activateFileViewerSelecting([history.shareURL(item)]) }
    func trash(_ item: CaptureItem) { if let s = item.savedURL, FileManager.default.fileExists(atPath: s.path) { try? FileManager.default.trashItem(at: s, resultingItemURL: nil) }; history.delete(item) }

    @discardableResult
    func exportCopy(of item: CaptureItem, to dir: URL? = nil) -> URL? {
        let src = history.url(item), targetDir = dir ?? config.saveDirectoryURL
        try? FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
        let dest = FileNamer.unique(dir: targetDir, base: FileNamer.name(prefix: config.filePrefix), ext: src.pathExtension)
        guard (try? FileManager.default.copyItem(at: src, to: dest)) != nil else { return nil }
        var updated = item; updated.savedPath = dest.path; history.update(updated); return dest
    }

    func exportGIF(from videoURL: URL, size: CGSize, range: CMTimeRange? = nil, save: Bool) async throws -> CaptureItem {
        showHUD("Creating GIF…", symbol: "hourglass")
        let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".gif")
        try await GIFMaker.convert(video: videoURL, to: out, fps: config.clampedGifFPS, maxWidth: config.clampedGifMaxWidth, range: range)
        let scale = min(1, CGFloat(config.clampedGifMaxWidth) / max(1, size.width))
        let item = try history.add(movie: out, kind: .gif, size: CGSize(width: size.width * scale, height: size.height * scale))
        return try finishExport(item, save: save)
    }

    func finishExport(_ item: CaptureItem, save: Bool) throws -> CaptureItem {
        if save, exportCopy(of: item) == nil {
            throw CaptureError.failed("Saved in Captures, but the export failed. Choose another folder and try again.")
        }
        return history.item(id: item.id) ?? item
    }

    func runCountdown(seconds: Int, on screen: NSScreen? = NSScreen.underCursor) async -> Bool {
        guard let screen else { return true }
        let fx = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 160, height: 160))
        fx.material = .hudWindow; fx.state = .active; fx.wantsLayer = true; fx.layer?.cornerRadius = 32; fx.layer?.masksToBounds = true
        let label = NSTextField(labelWithString: "")
        label.font = .monospacedDigitSystemFont(ofSize: 84, weight: .bold); label.textColor = .white; label.alignment = .center
        label.frame = NSRect(x: 0, y: 25, width: 160, height: 110); fx.addSubview(label)
        let p = NSPanel.floating(frame: NSRect(x: screen.frame.midX - 80, y: screen.frame.midY - 80, width: 160, height: 160), content: fx, level: .screenSaver, ignoresMouseEvents: true, isCaptureChrome: true)
        p.orderFrontRegardless(); var cancelled = false
        let g = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { if $0.keyCode == 53 { cancelled = true } }
        let l = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { if $0.keyCode == 53 { cancelled = true; return nil }; return $0 }
        for i in stride(from: seconds, to: 0, by: -1) where !cancelled {
            label.stringValue = "\(i)"; sound.pop()
            for _ in 0..<10 where !cancelled { try? await Task.sleep(for: .milliseconds(100)) }
        }
        [g, l].compactMap { $0 }.forEach(NSEvent.removeMonitor); p.orderOut(nil); try? await Task.sleep(for: .milliseconds(80))
        return !cancelled
    }

    func stopAll() {
        launchGeneration += 1
        recordingFlow.onStateChange = nil; recordingFlow.cancel(); activeScrolling?.cancel(); activeSelection?.finish(nil)
        allInOne.close(); quickAccess.closeAll(); pins.closeAll(); annotator.closeAll(); videoEditor.closeAll()
        if desktopIcons.hidden { desktopIcons.show() }; clipboard.resolvePromises(); history.flushWrites()
    }
}
