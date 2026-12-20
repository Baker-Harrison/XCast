import AppKit
import XCastKit

@MainActor
final class Capture {
    unowned let services: CaptureServices
    var lastArea: (display: CGDirectDisplayID, rect: CGRect)?
    private var busy = false, reserved = Set<String>()
    init(services: CaptureServices) { self.services = services }

    private func guarded(_ work: @escaping () async throws -> Void) {
        guard !busy, services.activeSelection == nil, services.context.ensure(.screenRecording, for: "Capture") else { return }
        busy = true
        Task {
            let hid = await services.desktopIcons.hideTemporarilyIfNeeded()
            do { try await work() } catch { report(error) }
            if hid { services.desktopIcons.restoreTemporary() }
            busy = false
        }
    }

    func captureArea() { captureInteractive(windowMode: false) }
    func captureWindow() { captureInteractive(windowMode: true) }

    private func captureInteractive(windowMode: Bool) {
        guarded {
            guard let o = await SelectionController.select(services: self.services, allowWindow: true, windowMode: windowMode) else { return }
            let isWin = if case .window = o.result { true } else { false }
            self.deliver(try await self.image(for: o.result, snapshot: o.snapshot), scale: o.result.screen.backingScaleFactor, isWindow: isWin)
        }
    }

    func captureFullscreen() {
        guarded {
            guard let s = NSScreen.underCursor else { return }
            self.deliver(try await self.services.screenCapture.captureDisplay(s.displayID), scale: s.backingScaleFactor)
        }
    }

    func capturePrevious() {
        guard let last = lastArea, let s = NSScreen.with(displayID: last.display) else { captureArea(); return }
        guarded { self.deliver(try await self.services.screenCapture.captureDisplay(last.display, sourceRect: last.rect), scale: s.backingScaleFactor) }
    }

    func selfTimer(seconds: Int? = nil) {
        let delay = seconds ?? services.config.clampedTimerSeconds
        guarded {
            guard let o = await SelectionController.select(services: self.services, allowWindow: false),
                  await self.services.runCountdown(seconds: delay, on: o.result.screen) else { return }
            self.deliver(try await self.image(for: o.result, snapshot: nil), scale: o.result.screen.backingScaleFactor)
        }
    }

    func captureText() {
        guarded {
            guard let o = await SelectionController.select(services: self.services, allowWindow: true) else { return }
            await self.services.recognizeAndCopy(try await self.image(for: o.result, snapshot: o.snapshot), showPreview: true)
        }
    }

    func scrollingCapture() {
        guarded {
            guard let o = await SelectionController.select(services: self.services, allowWindow: false) else { return }
            ScrollingCapture.start(services: self.services, screen: o.result.screen, rect: o.result.localRect)
        }
    }

    func image(for result: SelectionResult, snapshot: CGImage?) async throws -> CGImage {
        let screen = result.screen
        switch result {
        case .area(_, let rect):
            lastArea = (screen.displayID, rect)
            if services.config.freezeScreen, let snap = snapshot {
                let s = CGFloat(snap.width) / screen.frame.width
                if let c = snap.cropping(to: CGRect(x: rect.minX * s, y: rect.minY * s, width: rect.width * s, height: rect.height * s).integral) { return c }
            }
            return try await services.screenCapture.captureDisplay(screen.displayID, sourceRect: rect)
        case .fullscreen:
            if services.config.freezeScreen, let snap = snapshot { return snap }
            return try await services.screenCapture.captureDisplay(screen.displayID)
        case .window(let info, _): return try await services.screenCapture.captureWindow(info.id)
        }
    }

    func deliver(_ raw: CGImage, scale: CGFloat, isWindow: Bool = false) {
        let cfg = services.config; var img = raw, scale = scale
        if cfg.downscaleRetina && scale > 1, let r = img.resized(to: CGSize(width: CGFloat(img.width) / scale, height: CGFloat(img.height) / scale)) { img = r; scale = 1 }
        if isWindow && cfg.windowBackground { img = WindowBackground.apply(to: img, padding: 48 * scale) ?? img }
        services.sound.capture()
        let fmt = cfg.imageFormat, saveURL = cfg.saveToDisk ? reserveSaveURL(ext: fmt.ext) : nil
        let item = services.history.add(image: img, scale: scale, format: fmt, quality: cfg.jpgQuality, saveTo: saveURL) { [weak self] ok in
            if let saveURL { self?.reserved.remove(saveURL.path) }
            if !ok, saveURL != nil { self?.report(CaptureError.failed("Could not save screenshot")) }
        }
        if cfg.copyToClipboard { services.clipboard.copy(img) }
        if cfg.openAnnotator { services.annotator.open(image: img, item: item) }
        else if cfg.showQuickAccess { services.quickAccess.show(item) }
        else if cfg.copyToClipboard { services.showHUD("Copied to clipboard") }
    }

    func reserveSaveURL(ext: String, dir: URL? = nil) -> URL {
        let targetDir = dir ?? services.config.saveDirectoryURL
        try? FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
        let base = FileNamer.name(prefix: services.config.filePrefix)
        var url = FileNamer.unique(dir: targetDir, base: base, ext: ext), i = 2
        while reserved.contains(url.path) { url = FileNamer.unique(dir: targetDir, base: "\(base) (\(i))", ext: ext); i += 1 }
        reserved.insert(url.path); return url
    }
    func releaseSaveURL(_ url: URL) { reserved.remove(url.path) }

    @discardableResult
    func saveToDisk(_ img: CGImage, dir: URL? = nil) -> URL? {
        let cfg = services.config, url = reserveSaveURL(ext: cfg.imageFormat.ext, dir: dir); defer { releaseSaveURL(url) }
        do { try ImageExport.write(img, to: url, format: cfg.imageFormat, quality: cfg.jpgQuality); return url } catch { report(error); return nil }
    }

    func report(_ error: Error) { NSLog("XCast Capture error: \(error)"); services.showHUD(error.localizedDescription, symbol: "exclamationmark.triangle.fill") }
    private func withClipboardImage(_ run: (CGImage) -> Void) { guard let img = services.clipboard.image() else { services.showHUD("No image on clipboard", symbol: "doc.on.clipboard"); return }; run(img) }
    func annotateClipboard() { withClipboardImage { services.annotator.open(image: $0, item: nil) } }
    func pinClipboard() { withClipboardImage { services.pins.pin($0, scale: NSScreen.underCursor?.backingScaleFactor ?? 2) } }
    func openImageFile() { NSApp.activate(ignoringOtherApps: true); if let u = FileDialogs.chooseFile(types: [.image]), let img = ImageExport.load(u) { services.annotator.open(image: img, item: nil, fileURL: u) } }
}
