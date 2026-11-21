import AppKit
import XCastKit

@MainActor
final class Capture {
    unowned let services: CaptureServices
    var lastArea: (display: CGDirectDisplayID, rect: CGRect)?
    private var busy = false
    private var reserved = Set<String>()

    init(services: CaptureServices) {
        self.services = services
    }

    private func guarded(_ work: @escaping () async -> Void) {
        guard !busy, services.activeSelection == nil else { return }
        guard services.context.ensure(.screenRecording, for: "Capture") else { return }
        busy = true
        Task {
            let hid = await services.desktopIcons.hideTemporarilyIfNeeded()
            await work()
            if hid { services.desktopIcons.restoreTemporary() }
            busy = false
        }
    }

    func captureArea() {
        guarded {
            guard let o = await SelectionController.select(services: self.services, purpose: .screenshot) else { return }
            await self.finishSelection(o)
        }
    }

    func captureWindow() {
        guarded {
            guard let o = await SelectionController.select(services: self.services, purpose: .screenshot, windowMode: true) else { return }
            await self.finishSelection(o)
        }
    }

    func captureFullscreen() {
        guarded {
            let screen = NSScreen.under()
            do {
                let img = try await self.services.screenCapture.captureDisplay(screen.displayID)
                self.deliver(img, scale: screen.backingScaleFactor)
            } catch { self.report(error) }
        }
    }

    func capturePrevious() {
        guard let last = lastArea, let screen = NSScreen.with(displayID: last.display) else {
            captureArea()
            return
        }
        guarded {
            do {
                let img = try await self.services.screenCapture.captureDisplay(last.display, sourceRect: last.rect)
                self.deliver(img, scale: screen.backingScaleFactor)
            } catch { self.report(error) }
        }
    }

    func selfTimer(seconds: Int? = nil) {
        let delay = seconds ?? services.config.clampedTimerSeconds
        guarded {
            guard let o = await SelectionController.select(services: self.services, purpose: .timer) else { return }
            guard await self.services.runCountdown(seconds: delay, on: o.result.screen) else { return }
            do {
                let img = try await self.liveImage(for: o.result)
                self.deliver(img, scale: o.result.screen.backingScaleFactor)
            } catch { self.report(error) }
        }
    }

    func captureText() {
        guarded {
            guard let o = await SelectionController.select(services: self.services, purpose: .ocr) else { return }
            do {
                let img = try await self.image(for: o)
                let text = await self.services.recognizeText(img)
                if text.isEmpty {
                    self.services.showHUD("No text found", symbol: "text.magnifyingglass")
                } else {
                    self.services.clipboard.copyText(text)
                    self.services.sound.pop()
                    let preview = text.count > 60 ? String(text.prefix(60)) + "…" : text
                    self.services.showHUD("Copied text: \(preview.replacingOccurrences(of: "\n", with: " "))", symbol: "text.viewfinder")
                }
            } catch { self.report(error) }
        }
    }

    func scrollingCapture() {
        guarded {
            guard let o = await SelectionController.select(services: self.services, purpose: .scrolling) else { return }
            switch o.result {
            case .area(let s, let r): ScrollingCapture.start(services: self.services, screen: s, rect: r)
            case .fullscreen(let s): ScrollingCapture.start(services: self.services, screen: s, rect: CGRect(origin: .zero, size: s.frame.size))
            case .window(let info, let s): ScrollingCapture.start(services: self.services, screen: s, rect: s.localRect(fromCGGlobal: info.frame))
            }
        }
    }

    private func finishSelection(_ o: SelectionOutcome) async {
        do {
            let img = try await image(for: o)
            deliver(img, scale: o.result.screen.backingScaleFactor, isWindow: { if case .window = o.result { return true }; return false }())
        } catch { report(error) }
    }

    func image(for o: SelectionOutcome) async throws -> CGImage {
        let screen = o.result.screen
        switch o.result {
        case .area(_, let rect):
            lastArea = (screen.displayID, rect)
            if services.config.freezeScreen, let snap = o.snapshot {
                let s = CGFloat(snap.width) / screen.frame.width
                let px = CGRect(x: rect.minX * s, y: rect.minY * s, width: rect.width * s, height: rect.height * s).integral
                if let c = snap.cropping(to: px) { return c }
            }
            return try await services.screenCapture.captureDisplay(screen.displayID, sourceRect: rect)
        case .fullscreen:
            if services.config.freezeScreen, let snap = o.snapshot { return snap }
            return try await services.screenCapture.captureDisplay(screen.displayID)
        case .window(let info, _):
            return try await services.screenCapture.captureWindow(info.id)
        }
    }

    func liveImage(for r: SelectionResult) async throws -> CGImage {
        switch r {
        case .area(let s, let rect):
            lastArea = (s.displayID, rect)
            return try await services.screenCapture.captureDisplay(s.displayID, sourceRect: rect)
        case .fullscreen(let s): return try await services.screenCapture.captureDisplay(s.displayID)
        case .window(let info, _): return try await services.screenCapture.captureWindow(info.id)
        }
    }

    func deliver(_ raw: CGImage, scale: CGFloat, isWindow: Bool = false) {
        let cfg = services.config
        var img = raw
        var scale = scale
        if cfg.downscaleRetina && scale > 1 {
            if let r = img.resized(to: CGSize(width: CGFloat(img.width) / scale, height: CGFloat(img.height) / scale)) {
                img = r
                scale = 1
            }
        }
        if isWindow && cfg.windowBackground {
            var bg = BackgroundSettings()
            bg.enabled = true
            bg.padding = 48 * scale
            img = BackgroundRenderer.apply(bg, to: img) ?? img
        }
        services.sound.capture()
        let fmt = cfg.imageFormat
        let saveURL = cfg.saveToDisk ? reserveSaveURL(ext: fmt.ext) : nil
        let item = services.history.add(image: img, scale: scale, format: fmt, saveTo: saveURL) { [weak self] ok in
            if let saveURL { self?.reserved.remove(saveURL.path) }
            if !ok, saveURL != nil { self?.report(CaptureError.failed("Could not save screenshot")) }
        }
        if cfg.copyToClipboard { services.clipboard.copy(img) }
        if cfg.openAnnotator {
            services.annotator.open(image: img, item: item)
        } else if cfg.showQuickAccess {
            services.quickAccess.show(item)
        } else if cfg.copyToClipboard {
            services.showHUD("Copied to clipboard")
        }
    }

    func reserveSaveURL(ext: String, dir: URL? = nil) -> URL {
        let targetDir = dir ?? services.config.saveDirectoryURL
        try? FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
        let base = FileNamer.name(prefix: services.config.filePrefix)
        var url = FileNamer.unique(dir: targetDir, base: base, ext: ext)
        var i = 2
        while reserved.contains(url.path) {
            url = FileNamer.unique(dir: targetDir, base: "\(base) (\(i))", ext: ext)
            i += 1
        }
        reserved.insert(url.path)
        return url
    }

    func releaseSaveURL(_ url: URL) {
        reserved.remove(url.path)
    }

    @discardableResult
    func saveToDisk(_ img: CGImage, dir: URL? = nil) -> URL? {
        let cfg = services.config
        let targetDir = dir ?? cfg.saveDirectoryURL
        let fmt = cfg.imageFormat
        try? FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
        let url = FileNamer.unique(dir: targetDir, base: FileNamer.name(prefix: cfg.filePrefix), ext: fmt.ext)
        do {
            try ImageExport.write(img, to: url, format: fmt, quality: cfg.jpgQuality)
            return url
        } catch {
            report(error)
            return nil
        }
    }

    func report(_ error: Error) {
        NSLog("XCast Capture error: \(error)")
        services.showHUD(error.localizedDescription, symbol: "exclamationmark.triangle.fill")
    }

    func annotateClipboard() {
        guard let img = services.clipboard.image() else {
            services.showHUD("No image on clipboard", symbol: "doc.on.clipboard")
            return
        }
        services.annotator.open(image: img, item: nil)
    }

    func pinClipboard() {
        guard let img = services.clipboard.image() else {
            services.showHUD("No image on clipboard", symbol: "doc.on.clipboard")
            return
        }
        services.pins.pin(img, scale: NSScreen.under().backingScaleFactor)
    }

    func openImageFile() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image]
        p.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        if p.runModal() == .OK, let u = p.url { openFile(u) }
    }

    func openFile(_ u: URL) {
        if let img = ImageExport.load(u) { services.annotator.open(image: img, item: nil, fileURL: u) }
    }
}
