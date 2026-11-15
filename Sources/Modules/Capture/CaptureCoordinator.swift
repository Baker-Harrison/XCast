import AppKit
import XCastKit

@MainActor
final class Capture {
    static let shared = Capture()
    var lastArea: (display: CGDirectDisplayID, rect: CGRect)?
    private var busy = false

    private func guarded(_ work: @escaping () async -> Void) {
        guard !busy, SelectionController.active == nil else { return }
        guard ScreenCapture.hasPermission() else {
            Permissions.promptScreenRecording()
            return
        }
        busy = true
        Task {
            let hid = await DesktopIcons.shared.hideTemporarilyIfNeeded()
            await work()
            if hid { DesktopIcons.shared.restoreTemporary() }
            busy = false
        }
    }

    // MARK: screenshots

    func captureArea() {
        guarded {
            guard let o = await SelectionController.select(purpose: .screenshot) else { return }
            await self.finishSelection(o)
        }
    }

    func captureWindow() {
        guarded {
            guard let o = await SelectionController.select(purpose: .screenshot, windowMode: true) else { return }
            await self.finishSelection(o)
        }
    }

    func captureFullscreen() {
        guarded {
            let screen = NSScreen.under()
            do {
                let img = try await ScreenCapture.captureDisplay(screen.displayID)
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
                let img = try await ScreenCapture.captureDisplay(last.display, sourceRect: last.rect)
                self.deliver(img, scale: screen.backingScaleFactor)
            } catch { self.report(error) }
        }
    }

    func selfTimer(seconds: Int = Prefs.timerSeconds) {
        guarded {
            guard let o = await SelectionController.select(purpose: .timer) else { return }
            guard await Countdown.run(seconds: seconds, on: o.result.screen) else { return }
            do {
                let img = try await self.liveImage(for: o.result)
                self.deliver(img, scale: o.result.screen.backingScaleFactor)
            } catch { self.report(error) }
        }
    }

    func captureText() {
        guarded {
            guard let o = await SelectionController.select(purpose: .ocr) else { return }
            do {
                let img = try await self.image(for: o)
                let text = await OCR.recognize(img)
                if text.isEmpty {
                    Toast.show("No text found", symbol: "text.magnifyingglass")
                } else {
                    Clipboard.copyText(text)
                    Sound.pop()
                    let preview = text.count > 60 ? String(text.prefix(60)) + "…" : text
                    Toast.show("Copied text: \(preview.replacingOccurrences(of: "\n", with: " "))", symbol: "text.viewfinder")
                }
            } catch { self.report(error) }
        }
    }

    func scrollingCapture() {
        guarded {
            guard let o = await SelectionController.select(purpose: .scrolling) else { return }
            switch o.result {
            case .area(let s, let r): ScrollingCapture.start(screen: s, rect: r)
            case .fullscreen(let s): ScrollingCapture.start(screen: s, rect: CGRect(origin: .zero, size: s.frame.size))
            case .window(let info, let s): ScrollingCapture.start(screen: s, rect: s.localRect(fromCGGlobal: info.frame))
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
            if Prefs.freezeScreen, let snap = o.snapshot {
                let s = CGFloat(snap.width) / screen.frame.width
                let px = CGRect(x: rect.minX * s, y: rect.minY * s, width: rect.width * s, height: rect.height * s).integral
                if let c = snap.cropping(to: px) { return c }
            }
            return try await ScreenCapture.captureDisplay(screen.displayID, sourceRect: rect)
        case .fullscreen:
            if Prefs.freezeScreen, let snap = o.snapshot { return snap }
            return try await ScreenCapture.captureDisplay(screen.displayID)
        case .window(let info, _):
            return try await ScreenCapture.captureWindow(info.id)
        }
    }

    func liveImage(for r: SelectionResult) async throws -> CGImage {
        switch r {
        case .area(let s, let rect):
            lastArea = (s.displayID, rect)
            return try await ScreenCapture.captureDisplay(s.displayID, sourceRect: rect)
        case .fullscreen(let s): return try await ScreenCapture.captureDisplay(s.displayID)
        case .window(let info, _): return try await ScreenCapture.captureWindow(info.id)
        }
    }

    // MARK: delivery

    func deliver(_ raw: CGImage, scale: CGFloat, isWindow: Bool = false) {
        var img = raw
        var scale = scale
        if Prefs.downscaleRetina && scale > 1 {
            if let r = img.resized(to: CGSize(width: CGFloat(img.width) / scale, height: CGFloat(img.height) / scale)) {
                img = r
                scale = 1
            }
        }
        if isWindow && Prefs.windowBackground {
            var bg = BackgroundSettings()
            bg.enabled = true
            bg.padding = 48 * scale
            img = BackgroundRenderer.apply(bg, to: img) ?? img
        }
        Sound.capture()
        let fmt = Prefs.imageFormat
        let saveURL = Prefs.saveToDisk ? reserveSaveURL(ext: fmt.ext) : nil
        let item = History.shared.add(image: img, scale: scale, format: fmt, saveTo: saveURL) { [weak self] ok in
            if let saveURL { self?.reserved.remove(saveURL.path) }
            if !ok, saveURL != nil { self?.report(CaptureError.failed("Could not save screenshot")) }
        }
        if Prefs.copyToClipboard { Clipboard.copy(img) }
        if Prefs.openAnnotator {
            Annotator.open(image: img, item: item)
        } else if Prefs.showQuickAccess {
            QuickAccess.shared.show(item)
        } else if Prefs.copyToClipboard {
            Toast.show("Copied to clipboard")
        }
        if !Prefs.keepHistory { /* history file is kept only for the session's quick-access usage */ }
    }

    private var reserved = Set<String>()

    /// Picks a unique file name in the save folder, accounting for files still being written.
    func reserveSaveURL(ext: String, dir: URL = Prefs.saveDirectory) -> URL {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let base = FileNamer.name()
        var url = FileNamer.unique(dir: dir, base: base, ext: ext)
        var i = 2
        while reserved.contains(url.path) {
            url = FileNamer.unique(dir: dir, base: "\(base) (\(i))", ext: ext)
            i += 1
        }
        reserved.insert(url.path)
        return url
    }

    @discardableResult
    func saveToDisk(_ img: CGImage, dir: URL = Prefs.saveDirectory) -> URL? {
        let fmt = Prefs.imageFormat
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = FileNamer.unique(dir: dir, base: FileNamer.name(), ext: fmt.ext)
        do {
            try ImageExport.write(img, to: url, format: fmt)
            return url
        } catch {
            report(error)
            return nil
        }
    }

    func report(_ error: Error) {
        NSLog("XCast Capture error: \(error)")
        Toast.show(error.localizedDescription, symbol: "exclamationmark.triangle.fill", duration: 2.5)
    }

    // MARK: clipboard / files

    func annotateClipboard() {
        guard let img = Clipboard.image() else { Toast.show("No image on clipboard", symbol: "doc.on.clipboard"); return }
        Annotator.open(image: img, item: nil)
    }

    func pinClipboard() {
        guard let img = Clipboard.image() else { Toast.show("No image on clipboard", symbol: "doc.on.clipboard"); return }
        PinWindow.pin(img, scale: NSScreen.under().backingScaleFactor)
    }

    func openImageFile() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image]
        p.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        if p.runModal() == .OK, let u = p.url { openFile(u) }
    }

    func openFile(_ u: URL) {
        if let img = ImageExport.load(u) { Annotator.open(image: img, item: nil, fileURL: u) }
    }
}

@MainActor
enum Permissions {
    static func promptScreenRecording() {
        ScreenCapture.requestPermission()
        Toast.show("Capture needs Screen Recording permission", symbol: "rectangle.dashed.badge.record")
        XCastHost.openPermissions()
    }

    static func ensureAccessibility(reason: String) -> Bool {
        if AXIsProcessTrusted() { return true }
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        Toast.show("Allow XCast in Accessibility for \(reason)", symbol: "hand.raised.fill", duration: 3)
        return false
    }
}
