import AppKit
import AVFoundation
import ScreenCaptureKit
import SwiftUI
import XCastKit

@MainActor
final class RecordingFlow: ObservableObject {
    enum Phase { case setup, countdown, recording, paused, finishing }
    unowned let services: CaptureServices
    @Published var phase: Phase = .setup
    @Published var elapsed: TimeInterval = 0
    @Published var gif = false
    var onStateChange: ((Bool) -> Void)?
    private var recorder: ScreenRecorder?, selection: SelectionResult?, border: BorderWindow?, controls: NSPanel?
    private var clicks: ClickVisualizer?, keys: KeystrokeHUD?, webcam: WebcamWindow?, timer: Timer?, startedAt = Date(), accumulated: TimeInterval = 0, starting = false
    private(set) var isActive = false

    init(services: CaptureServices) { self.services = services }
    var isRecording: Bool { phase == .recording || phase == .paused }
    var elapsedString: String { XCastFormat.clock(elapsed) }

    func toggle(gif: Bool) {
        if isRecording { Task { await stop() }; return }
        if isActive { cancel(); return }
        guard services.context.ensure(.screenRecording, for: "Capture") else { return }
        let generation = recorderID
        Task {
            guard generation == recorderID, let o = await SelectionController.select(services: services, allowWindow: true),
                  generation == recorderID else { return }
            isActive = true; self.gif = gif; phase = .setup; elapsed = 0; selection = o.result
            let screen = o.result.screen, cocoa = screen.cocoaRect(fromLocal: o.result.localRect)
            if case .fullscreen = o.result {} else { border = BorderWindow(rect: cocoa); border?.orderFrontRegardless() }
            controls?.orderOut(nil)
            let host = NSHostingView(rootView: RecordingControlsView(flow: self, settings: services.settings)), size = host.fittingSize, vf = screen.visibleFrame
            var origin = NSPoint(x: cocoa.midX - size.width / 2, y: cocoa.minY - size.height - 12)
            if origin.y < vf.minY + 8 { origin.y = max(cocoa.minY + 16, vf.minY + 16) }
            origin.x = min(max(origin.x, vf.minX + 8), vf.maxX - size.width - 8)
            let p = NSPanel.floating(frame: NSRect(origin: origin, size: size), content: host, movableByBackground: true, isCaptureChrome: true)
            p.orderFrontRegardless(); controls = p; updateWebcam(); onStateChange?(true)
        }
    }

    func updateWebcam() {
        guard isActive else { return }
        if services.config.recWebcam {
            guard webcam == nil else { return }
            Task {
                guard await AVCaptureDevice.requestAccess(for: .video) else { services.showHUD("Camera access denied", symbol: "video.slash.fill"); services.settings.value.recWebcam = false; return }
                guard isActive, services.config.recWebcam, webcam == nil, let sel = selection else { return }
                let w = WebcamWindow(corner: sel.screen.cocoaRect(fromLocal: sel.localRect))
                w.orderFrontRegardless(); webcam = w; services.visibleWindowIDs.insert(CGWindowID(w.windowNumber))
            }
        } else if let w = webcam { services.visibleWindowIDs.remove(CGWindowID(w.windowNumber)); w.stop(); w.orderOut(nil); webcam = nil }
    }

    private var startup: Task<Void, Never>?
    private var recorderID = UUID()

    func start() {
        guard !starting, phase == .setup, let sel = selection else { return }; starting = true
        startup = Task {
            defer { if !Task.isCancelled { starting = false; startup = nil } }
            guard !Task.isCancelled else { return }
            let cfg = services.config
            if cfg.recMic {
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                guard !Task.isCancelled else { return }
                guard granted else { services.showHUD("Microphone access denied", symbol: "mic.slash.fill"); services.settings.value.recMic = false; return }
                guard isActive, !Task.isCancelled else { return }
            }
            if cfg.recCountdown {
                phase = .countdown; controls?.orderOut(nil)
                let finished = await services.runCountdown(seconds: 3, on: sel.screen)
                guard !Task.isCancelled else { return }
                guard finished, isActive else { cancel(); return }
                controls?.orderFrontRegardless()
            }
            if cfg.recShowClicks { clicks = ClickVisualizer(); clicks?.ids.forEach { services.visibleWindowIDs.insert($0) } }
            if cfg.recShowKeys && services.context.ensure(.accessibility, for: "Capture") { keys = KeystrokeHUD(screen: sel.screen); if let k = keys { services.visibleWindowIDs.insert(CGWindowID(k.windowNumber)) } }
            do { try await startRecorder(sel); phase = .recording; startedAt = Date(); accumulated = 0; startTicker(); border?.setRecording(true); onStateChange?(true) }
            catch { if !Task.isCancelled { services.coordinator.report(error); cleanup() } }
        }
    }

    private func startRecorder(_ sel: SelectionResult) async throws {
        let c = try await services.screenCapture.shareable(), screen = sel.screen, filter: SCContentFilter, size: CGSize
        try Task.checkCancellation()
        var sourceRect: CGRect?
        switch sel {
        case .window(let info, _):
            guard let w = c.windows.first(where: { $0.windowID == info.id }) else { throw CaptureError.noWindow }
            filter = SCContentFilter(desktopIndependentWindow: w); let s = CGFloat(filter.pointPixelScale); size = CGSize(width: filter.contentRect.width * s, height: filter.contentRect.height * s)
        case .area(_, let rect):
            filter = try services.screenCapture.displayFilter(screen.displayID, content: c).0; sourceRect = rect; let s = CGFloat(filter.pointPixelScale); size = CGSize(width: rect.width * s, height: rect.height * s)
        case .fullscreen:
            let (f, d) = try services.screenCapture.displayFilter(screen.displayID, content: c); filter = f; let s = CGFloat(f.pointPixelScale); size = CGSize(width: CGFloat(d.width) * s, height: CGFloat(d.height) * s)
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4"), cfg = services.config
        let opts = ScreenRecorder.Options(width: Int(size.width), height: Int(size.height), sourceRect: sourceRect, fps: gif ? max(cfg.clampedGifFPS * 2, 30) : cfg.clampedRecFPS, showsCursor: cfg.recShowCursor, systemAudio: cfg.recSystemAudio && !gif, microphone: cfg.recMic && !gif, quality: cfg.recQuality)
        let token = UUID()
        recorderID = token
        let started = try await ScreenRecorder.start(filter: filter, options: opts, url: url) { [weak self] err in
            Task { @MainActor in guard let self, self.recorderID == token else { return }; self.services.coordinator.report(err); await self.stop() }
        }
        guard !Task.isCancelled, isActive else { await started.cancel(); throw CancellationError() }
        recorder = started
    }

    private func startTicker() {
        timer?.invalidate()
        timer = MainThread.repeating(every: 1, tolerance: 0.2) { [weak self] in
            guard let self, self.phase == .recording else { return }
            self.elapsed = self.accumulated + Date().timeIntervalSince(self.startedAt); self.onStateChange?(true)
        }
    }

    func togglePause() {
        guard let r = recorder else { return }
        if phase == .recording { r.pause(); accumulated += Date().timeIntervalSince(startedAt); phase = .paused; timer?.invalidate() }
        else if phase == .paused { r.resume(); startedAt = Date(); phase = .recording; startTicker() }
        border?.setRecording(phase == .recording); onStateChange?(true)
    }

    func restart() {
        guard !starting, let sel = selection, let r = recorder else { return }
        starting = true
        recorderID = UUID()
        recorder = nil
        startup = Task {
            defer { if !Task.isCancelled { starting = false; startup = nil } }
            await r.cancel()
            guard !Task.isCancelled else { return }
            timer?.invalidate()
            do { try await startRecorder(sel); phase = .recording; startedAt = Date(); accumulated = 0; elapsed = 0; startTicker() } catch { if !Task.isCancelled { services.coordinator.report(error); cleanup() } }
        }
    }

    func stop() async {
        guard let r = recorder else { cancel(); return }
        recorderID = UUID()
        phase = .finishing; recorder = nil; timer?.invalidate(); let isGif = gif; cleanup()
        do {
            let url = try await r.stop(), asset = AVURLAsset(url: url), cfg = services.config
            var size = CGSize(width: 1280, height: 720)
            if let track = try? await asset.loadTracks(withMediaType: .video).first, let s = try? await track.load(.naturalSize) { size = s }
            let finalItem: CaptureItem
            if isGif {
                finalItem = try await services.exportGIF(from: url, size: size, save: cfg.saveToDisk)
                try? FileManager.default.removeItem(at: url)
            } else {
                let item = try services.history.add(movie: url, kind: .video, size: size)
                finalItem = try services.finishExport(item, save: cfg.saveToDisk)
            }
            services.sound.capture(); if cfg.copyToClipboard { services.clipboard.copyFile(services.history.shareURL(finalItem)) }
            services.showHUD(isGif ? "GIF saved" : "Recording saved"); if cfg.showQuickAccess { services.quickAccess.show(finalItem) }
        } catch { services.coordinator.report(error) }
    }

    func cancel() {
        recorderID = UUID()
        startup?.cancel()
        startup = nil
        starting = false
        if let r = recorder { Task { await r.cancel() } }
        recorder = nil
        cleanup()
    }

    private func cleanup() {
        timer?.invalidate(); timer = nil; border?.orderOut(nil); border = nil; controls?.orderOut(nil); controls = nil
        if let c = clicks { c.ids.forEach { services.visibleWindowIDs.remove($0) }; c.stop() }; clicks = nil
        if let k = keys { services.visibleWindowIDs.remove(CGWindowID(k.windowNumber)); k.stop() }; keys = nil
        if let w = webcam { services.visibleWindowIDs.remove(CGWindowID(w.windowNumber)); w.stop(); w.orderOut(nil) }; webcam = nil
        selection = nil; isActive = false; if phase != .finishing { phase = .setup }; onStateChange?(false)
    }
}
