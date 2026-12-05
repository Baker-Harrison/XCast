import AppKit
import AVFoundation
import ScreenCaptureKit
import SwiftUI
import XCastKit

@MainActor
final class RecordingUIState: ObservableObject {
    enum Phase { case setup, countdown, recording, paused, finishing }
    @Published var phase: Phase = .setup
    @Published var elapsed: TimeInterval = 0
    @Published var gif = false
    @Published var systemAudio: Bool { didSet { settings.value.recSystemAudio = systemAudio } }
    @Published var mic: Bool { didSet { settings.value.recMic = mic } }
    @Published var webcam: Bool { didSet { settings.value.recWebcam = webcam; onWebcamChange() } }
    @Published var clicks: Bool { didSet { settings.value.recShowClicks = clicks } }
    @Published var keys: Bool { didSet { settings.value.recShowKeys = keys } }
    @Published var cursor: Bool { didSet { settings.value.recShowCursor = cursor } }

    private let settings: SettingsStore<CaptureSettings>, onWebcamChange: () -> Void

    init(settings: SettingsStore<CaptureSettings>, onWebcamChange: @escaping () -> Void) {
        self.settings = settings; self.onWebcamChange = onWebcamChange
        let v = settings.value
        systemAudio = v.recSystemAudio; mic = v.recMic; webcam = v.recWebcam
        clicks = v.recShowClicks; keys = v.recShowKeys; cursor = v.recShowCursor
    }
}

@MainActor
final class RecordingFlow {
    unowned let services: CaptureServices
    lazy var ui = RecordingUIState(settings: services.settings) { [weak self] in self?.updateWebcam() }
    var onStateChange: ((Bool) -> Void)?

    private var recorder: ScreenRecorder?, selection: SelectionResult?, border: BorderWindow?, controls: NSPanel?
    private var clicks: ClickVisualizer?, keys: KeystrokeHUD?, webcam: WebcamWindow?, timer: Timer?
    private var startedAt = Date(), accumulated: TimeInterval = 0, starting = false
    private(set) var isActive = false

    init(services: CaptureServices) { self.services = services }
    var isRecording: Bool { ui.phase == .recording || ui.phase == .paused }
    var elapsedString: String { formatDuration(ui.elapsed) }

    func toggle(gif: Bool) {
        if isRecording { Task { await stop() }; return }
        if isActive { cancel(); return }
        guard services.context.ensure(.screenRecording, for: "Capture") else { return }
        Task { await begin(gif: gif) }
    }

    private func begin(gif: Bool) async {
        guard let o = await SelectionController.select(services: services, purpose: .recording) else { return }
        isActive = true; ui.gif = gif; ui.phase = .setup; ui.elapsed = 0; selection = o.result
        let screen = o.result.screen, cocoa = screen.cocoaRect(fromLocal: recordRectLocal(o.result))
        if case .fullscreen = o.result {} else { border = BorderWindow(rect: cocoa); border?.orderFrontRegardless() }
        showControls(near: cocoa, screen: screen); updateWebcam(); onStateChange?(true)
    }

    private func recordRectLocal(_ r: SelectionResult) -> CGRect {
        switch r {
        case .area(_, let rect): return rect
        case .fullscreen(let s): return CGRect(origin: .zero, size: s.frame.size)
        case .window(let info, let s): return s.localRect(fromCGGlobal: info.frame)
        }
    }

    private func showControls(near rect: CGRect, screen: NSScreen) {
        controls?.orderOut(nil)
        let host = NSHostingView(rootView: RecordingControlsView(ui: ui, flow: self))
        let size = host.fittingSize, vf = screen.visibleFrame
        var origin = NSPoint(x: rect.midX - size.width / 2, y: rect.minY - size.height - 12)
        if origin.y < vf.minY + 8 { origin.y = max(rect.minY + 16, vf.minY + 16) }
        origin.x = min(max(origin.x, vf.minX + 8), vf.maxX - size.width - 8)
        let p = NSPanel.floating(frame: NSRect(origin: origin, size: size), content: host, movableByBackground: true, isCaptureChrome: true)
        p.orderFrontRegardless(); controls = p
    }

    func updateWebcam() {
        guard isActive else { return }
        if ui.webcam {
            guard webcam == nil else { return }
            Task {
                guard await AVCaptureDevice.requestAccess(for: .video) else {
                    services.showHUD("Camera access denied", symbol: "video.slash.fill"); ui.webcam = false; return
                }
                guard isActive, ui.webcam, webcam == nil, let sel = selection else { return }
                let w = WebcamWindow(corner: sel.screen.cocoaRect(fromLocal: recordRectLocal(sel)))
                w.orderFrontRegardless(); webcam = w; services.visibleWindowIDs.insert(CGWindowID(w.windowNumber))
            }
        } else if let w = webcam {
            services.visibleWindowIDs.remove(CGWindowID(w.windowNumber)); w.stop(); w.orderOut(nil); webcam = nil
        }
    }

    func start() {
        guard !starting, ui.phase == .setup, let sel = selection else { return }
        starting = true
        Task {
            defer { starting = false }
            if ui.mic {
                guard await AVCaptureDevice.requestAccess(for: .audio) else {
                    services.showHUD("Microphone access denied", symbol: "mic.slash.fill"); ui.mic = false; return
                }
                guard isActive else { return }
            }
            if services.config.recCountdown {
                ui.phase = .countdown; controls?.orderOut(nil)
                guard await services.runCountdown(seconds: 3, on: sel.screen), isActive else { cancel(); return }
                controls?.orderFrontRegardless()
            }
            if ui.clicks { clicks = ClickVisualizer(); clicks?.ids.forEach { services.visibleWindowIDs.insert($0) } }
            if ui.keys && services.context.ensure(.accessibility, for: "Capture") {
                keys = KeystrokeHUD(screen: sel.screen)
                if let k = keys { services.visibleWindowIDs.insert(CGWindowID(k.windowNumber)) }
            }
            do {
                try await startRecorder(sel)
                ui.phase = .recording; startedAt = Date(); accumulated = 0
                startTicker(); border?.setRecording(true); onStateChange?(true)
            } catch { services.coordinator.report(error); cleanup() }
        }
    }

    private func startRecorder(_ sel: SelectionResult) async throws {
        let c = try await services.screenCapture.shareable(), screen = sel.screen
        let filter: SCContentFilter, size: CGSize
        var sourceRect: CGRect?
        switch sel {
        case .window(let info, _):
            guard let w = c.windows.first(where: { $0.windowID == info.id }) else { throw CaptureError.noWindow }
            filter = SCContentFilter(desktopIndependentWindow: w)
            let s = CGFloat(filter.pointPixelScale); size = CGSize(width: filter.contentRect.width * s, height: filter.contentRect.height * s)
        case .area(_, let rect):
            filter = try services.screenCapture.displayFilter(screen.displayID, content: c).0; sourceRect = rect
            let s = CGFloat(filter.pointPixelScale); size = CGSize(width: rect.width * s, height: rect.height * s)
        case .fullscreen:
            let (f, d) = try services.screenCapture.displayFilter(screen.displayID, content: c); filter = f
            let s = CGFloat(f.pointPixelScale); size = CGSize(width: CGFloat(d.width) * s, height: CGFloat(d.height) * s)
        }
        let r = ScreenRecorder()
        r.onError = { [weak self] err in guard let self else { return }; self.services.coordinator.report(err); Task { await self.stop() } }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4"), cfg = services.config
        let opts = ScreenRecorder.Options(width: Int(size.width), height: Int(size.height), sourceRect: sourceRect,
                                          fps: ui.gif ? max(cfg.clampedGifFPS * 2, 30) : cfg.clampedRecFPS, showsCursor: ui.cursor,
                                          systemAudio: ui.systemAudio && !ui.gif, microphone: ui.mic && !ui.gif, quality: cfg.recQuality)
        try await r.start(filter: filter, options: opts, url: url); recorder = r
    }

    private func startTicker() {
        timer?.invalidate()
        timer = MainThread.repeating(every: 1, tolerance: 0.2) { [weak self] in
            guard let self, self.ui.phase == .recording else { return }
            self.ui.elapsed = self.accumulated + Date().timeIntervalSince(self.startedAt)
            self.onStateChange?(true)
        }
    }

    func togglePause() {
        guard let r = recorder else { return }
        if ui.phase == .recording { r.pause(); accumulated += Date().timeIntervalSince(startedAt); ui.phase = .paused; timer?.invalidate() }
        else if ui.phase == .paused { r.resume(); startedAt = Date(); ui.phase = .recording; startTicker() }
        border?.setRecording(ui.phase == .recording); onStateChange?(true)
    }

    func restart() {
        guard let sel = selection, let r = recorder else { return }
        Task {
            await r.cancel(); recorder = nil; timer?.invalidate()
            do { try await startRecorder(sel); ui.phase = .recording; startedAt = Date(); accumulated = 0; ui.elapsed = 0; startTicker() }
            catch { services.coordinator.report(error); cleanup() }
        }
    }

    func stop() async {
        guard let r = recorder else { cleanup(); return }
        ui.phase = .finishing; recorder = nil; timer?.invalidate()
        let gif = ui.gif; cleanup()
        do {
            let url = try await r.stop(), asset = AVURLAsset(url: url), cfg = services.config
            var size = CGSize(width: 1280, height: 720)
            if let track = try? await asset.loadTracks(withMediaType: .video).first, let s = try? await track.load(.naturalSize) { size = s }
            let item: CaptureItem
            if gif {
                defer { try? FileManager.default.removeItem(at: url) }
                services.showHUD("Creating GIF…", symbol: "hourglass")
                let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".gif")
                try await GIFMaker.convertIsolated(video: url, to: out, fps: cfg.clampedGifFPS, maxWidth: cfg.clampedGifMaxWidth)
                let scale = min(1, CGFloat(cfg.clampedGifMaxWidth) / size.width)
                item = services.history.add(movie: out, kind: .gif, size: CGSize(width: size.width * scale, height: size.height * scale))
            } else {
                item = services.history.add(movie: url, kind: .video, size: size)
            }
            services.sound.capture()
            if cfg.saveToDisk { services.exportCopy(of: item) }
            let finalItem = services.history.item(id: item.id) ?? item
            if cfg.copyToClipboard { services.clipboard.copyFile(services.history.shareURL(finalItem)) }
            services.showHUD(gif ? "GIF saved" : "Recording saved", symbol: "checkmark.circle.fill")
            if cfg.showQuickAccess { services.quickAccess.show(finalItem) }
        } catch { services.coordinator.report(error) }
    }

    func cancel() { if let r = recorder { Task { await r.cancel() } }; recorder = nil; cleanup() }

    private func cleanup() {
        timer?.invalidate(); timer = nil
        border?.orderOut(nil); border = nil; controls?.orderOut(nil); controls = nil
        if let c = clicks { c.ids.forEach { services.visibleWindowIDs.remove($0) }; c.stop() }; clicks = nil
        if let k = keys { services.visibleWindowIDs.remove(CGWindowID(k.windowNumber)); k.stop() }; keys = nil
        if let w = webcam { services.visibleWindowIDs.remove(CGWindowID(w.windowNumber)); w.stop(); w.orderOut(nil) }; webcam = nil
        selection = nil; isActive = false
        if ui.phase != .finishing { ui.phase = .setup }
        onStateChange?(false)
    }
}

final class WebcamView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func scrollWheel(with e: NSEvent) {
        guard let w = window else { return }
        let f = w.frame, s = min(max(f.width * (e.scrollingDeltaY > 0 ? 1.05 : 1 / 1.05), 100), 500)
        w.setFrame(NSRect(x: f.midX - s / 2, y: f.midY - s / 2, width: s, height: s), display: true)
        layer?.cornerRadius = s / 2; layer?.sublayers?.forEach { $0.frame = bounds }
    }
}
