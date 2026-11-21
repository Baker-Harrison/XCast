import AppKit
import XCastKit
import SwiftUI
import AVFoundation
import ScreenCaptureKit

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

    private let settings: SettingsStore<CaptureSettings>
    private let onWebcamChange: () -> Void

    init(settings: SettingsStore<CaptureSettings>, onWebcamChange: @escaping () -> Void) {
        self.settings = settings
        self.onWebcamChange = onWebcamChange
        let value = settings.value
        systemAudio = value.recSystemAudio
        mic = value.recMic
        webcam = value.recWebcam
        clicks = value.recShowClicks
        keys = value.recShowKeys
        cursor = value.recShowCursor
    }
}

@MainActor
final class RecordingFlow {
    unowned let services: CaptureServices
    lazy var ui = RecordingUIState(settings: services.settings) { [weak self] in self?.updateWebcam() }
    var onStateChange: ((Bool) -> Void)?

    private var recorder: ScreenRecorder?
    private var selection: SelectionResult?
    private var border: BorderWindow?
    private var controls: NSPanel?
    private var clicks: ClickVisualizer?
    private var keys: KeystrokeHUD?
    private var webcam: WebcamWindow?
    private var timer: Timer?
    private var startedAt = Date()
    private var accumulated: TimeInterval = 0
    private(set) var isActive = false

    init(services: CaptureServices) {
        self.services = services
    }

    var isRecording: Bool { ui.phase == .recording || ui.phase == .paused }

    func toggle(gif: Bool) {
        if isRecording { Task { await stop() }; return }
        if isActive { cancel(); return }
        guard services.context.ensure(.screenRecording, for: "Capture") else { return }
        Task { await begin(gif: gif) }
    }

    private func begin(gif: Bool) async {
        guard let o = await SelectionController.select(services: services, purpose: .recording) else { return }
        isActive = true
        ui.gif = gif
        ui.phase = .setup
        ui.elapsed = 0
        selection = o.result
        let screen = o.result.screen
        let local = recordRectLocal(o.result)
        let cocoa = screen.cocoaRect(fromLocal: local)
        if case .fullscreen = o.result {} else {
            border = BorderWindow(rect: cocoa)
            border?.orderFrontRegardless()
        }
        showControls(near: cocoa, screen: screen)
        updateWebcam()
        onStateChange?(true)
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
        let size = host.fittingSize
        var origin = NSPoint(x: rect.midX - size.width / 2, y: rect.minY - size.height - 12)
        let vf = screen.visibleFrame
        if origin.y < vf.minY + 8 { origin.y = max(rect.minY + 16, vf.minY + 16) }
        origin.x = min(max(origin.x, vf.minX + 8), vf.maxX - size.width - 8)
        let p = NSPanel.floating(
            frame: NSRect(origin: origin, size: size),
            content: host,
            movableByBackground: true,
            isCaptureChrome: true
        )
        p.orderFrontRegardless()
        controls = p
    }

    func updateWebcam() {
        guard isActive else { return }
        if ui.webcam {
            if webcam == nil {
                Task {
                    guard await AVCaptureDevice.requestAccess(for: .video) else {
                        services.showHUD("Camera access denied", symbol: "video.slash.fill")
                        ui.webcam = false
                        return
                    }
                    guard let sel = selection else { return }
                    let rect = sel.screen.cocoaRect(fromLocal: recordRectLocal(sel))
                    let w = WebcamWindow(corner: rect)
                    w.orderFrontRegardless()
                    webcam = w
                    services.visibleWindowIDs.insert(CGWindowID(w.windowNumber))
                }
            }
        } else if let w = webcam {
            services.visibleWindowIDs.remove(CGWindowID(w.windowNumber))
            w.stop()
            w.orderOut(nil)
            webcam = nil
        }
    }

    func start() {
        guard let sel = selection else { return }
        Task {
            if ui.mic {
                guard await AVCaptureDevice.requestAccess(for: .audio) else {
                    services.showHUD("Microphone access denied", symbol: "mic.slash.fill")
                    ui.mic = false
                    return
                }
            }
            if services.config.recCountdown {
                ui.phase = .countdown
                controls?.orderOut(nil)
                guard await services.runCountdown(seconds: 3, on: sel.screen) else { cancel(); return }
                controls?.orderFrontRegardless()
            }
            if ui.clicks {
                clicks = ClickVisualizer()
                clicks?.ids.forEach { services.visibleWindowIDs.insert($0) }
            }
            if ui.keys {
                if services.context.ensure(.accessibility, for: "Capture") {
                    keys = KeystrokeHUD(screen: sel.screen)
                    if let k = keys { services.visibleWindowIDs.insert(CGWindowID(k.windowNumber)) }
                }
            }
            do {
                try await startRecorder(sel)
                ui.phase = .recording
                startedAt = Date()
                accumulated = 0
                startTicker()
                border?.setRecording(true)
                onStateChange?(true)
            } catch {
                services.coordinator.report(error)
                cleanup()
            }
        }
    }

    private func startRecorder(_ sel: SelectionResult) async throws {
        let c = try await services.screenCapture.shareable()
        let screen = sel.screen
        let filter: SCContentFilter
        var sourceRect: CGRect?
        var size: CGSize
        switch sel {
        case .window(let info, _):
            guard let w = c.windows.first(where: { $0.windowID == info.id }) else { throw CaptureError.noWindow }
            filter = SCContentFilter(desktopIndependentWindow: w)
            let s = CGFloat(filter.pointPixelScale)
            size = CGSize(width: filter.contentRect.width * s, height: filter.contentRect.height * s)
        case .area(_, let rect):
            filter = try services.screenCapture.displayFilter(screen.displayID, content: c).0
            sourceRect = rect
            let s = CGFloat(filter.pointPixelScale)
            size = CGSize(width: rect.width * s, height: rect.height * s)
        case .fullscreen:
            let (f, d) = try services.screenCapture.displayFilter(screen.displayID, content: c)
            filter = f
            let s = CGFloat(f.pointPixelScale)
            size = CGSize(width: CGFloat(d.width) * s, height: CGFloat(d.height) * s)
        }
        let r = ScreenRecorder()
        r.onError = { [weak self] err in
            guard let self else { return }
            self.services.coordinator.report(err)
            Task { await self.stop() }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        let cfg = services.config
        let opts = ScreenRecorder.Options(width: Int(size.width), height: Int(size.height), sourceRect: sourceRect,
                                          fps: ui.gif ? max(cfg.clampedGifFPS * 2, 30) : cfg.clampedRecFPS,
                                          showsCursor: ui.cursor, systemAudio: ui.systemAudio && !ui.gif, microphone: ui.mic && !ui.gif,
                                          quality: cfg.recQuality)
        try await r.start(filter: filter, options: opts, url: url)
        recorder = r
    }

    private func startTicker() {
        timer?.invalidate()
        timer = MainThread.repeating(every: 1, tolerance: 0.2) { [weak self] in self?.tick() }
    }

    private func tick() {
        guard ui.phase == .recording else { return }
        ui.elapsed = accumulated + Date().timeIntervalSince(startedAt)
        onStateChange?(true)
    }

    var elapsedString: String { formatDuration(ui.elapsed) }

    func togglePause() {
        guard let r = recorder else { return }
        if ui.phase == .recording {
            r.pause()
            accumulated += Date().timeIntervalSince(startedAt)
            ui.phase = .paused
            timer?.invalidate()
        } else if ui.phase == .paused {
            r.resume()
            startedAt = Date()
            ui.phase = .recording
            startTicker()
        }
        border?.setRecording(ui.phase == .recording)
        onStateChange?(true)
    }

    func restart() {
        guard let sel = selection, let r = recorder else { return }
        Task {
            await r.cancel()
            recorder = nil
            timer?.invalidate()
            do {
                try await startRecorder(sel)
                ui.phase = .recording
                startedAt = Date()
                accumulated = 0
                ui.elapsed = 0
                startTicker()
            } catch { services.coordinator.report(error); cleanup() }
        }
    }

    func stop() async {
        guard let r = recorder else { cleanup(); return }
        ui.phase = .finishing
        recorder = nil
        timer?.invalidate()
        let gif = ui.gif
        cleanup()
        do {
            let url = try await r.stop()
            let asset = AVURLAsset(url: url)
            var size = CGSize(width: 1280, height: 720)
            if let track = try? await asset.loadTracks(withMediaType: .video).first, let s = try? await track.load(.naturalSize) { size = s }
            let cfg = services.config
            var item: CaptureItem
            if gif {
                services.showHUD("Creating GIF…", symbol: "hourglass")
                let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".gif")
                try await GIFMaker.convertIsolated(video: url, to: out, fps: cfg.clampedGifFPS, maxWidth: cfg.clampedGifMaxWidth)
                try? FileManager.default.removeItem(at: url)
                let scale = min(1, CGFloat(cfg.clampedGifMaxWidth) / size.width)
                item = services.history.add(movie: out, kind: .gif, size: CGSize(width: size.width * scale, height: size.height * scale))
            } else {
                item = services.history.add(movie: url, kind: .video, size: size)
            }
            services.sound.capture()
            if cfg.saveToDisk {
                let src = services.history.url(item)
                let saveDir = cfg.saveDirectoryURL
                try? FileManager.default.createDirectory(at: saveDir, withIntermediateDirectories: true)
                let dest = FileNamer.unique(dir: saveDir, base: FileNamer.name(prefix: cfg.filePrefix), ext: src.pathExtension)
                if (try? FileManager.default.copyItem(at: src, to: dest)) != nil {
                    item.savedPath = dest.path
                    services.history.update(item)
                }
            }
            if cfg.copyToClipboard { services.clipboard.copyFile(services.history.shareURL(item)) }
            services.showHUD(gif ? "GIF saved" : "Recording saved", symbol: "checkmark.circle.fill")
            if cfg.showQuickAccess { services.quickAccess.show(item) }
        } catch {
            services.coordinator.report(error)
        }
    }

    func cancel() {
        if let r = recorder { Task { await r.cancel() } }
        recorder = nil
        cleanup()
    }

    private func cleanup() {
        timer?.invalidate()
        timer = nil
        border?.orderOut(nil); border = nil
        controls?.orderOut(nil); controls = nil
        if let c = clicks { c.ids.forEach { services.visibleWindowIDs.remove($0) }; c.stop() }
        clicks = nil
        if let k = keys { services.visibleWindowIDs.remove(CGWindowID(k.windowNumber)); k.stop() }
        keys = nil
        if let w = webcam { services.visibleWindowIDs.remove(CGWindowID(w.windowNumber)); w.stop(); w.orderOut(nil) }
        webcam = nil
        selection = nil
        isActive = false
        if ui.phase != .finishing { ui.phase = .setup }
        onStateChange?(false)
    }
}

final class WebcamView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func scrollWheel(with e: NSEvent) {
        guard let w = window else { return }
        let f = w.frame
        let d = e.scrollingDeltaY > 0 ? 1.05 : 1 / 1.05
        let s = min(max(f.width * d, 100), 500)
        w.setFrame(NSRect(x: f.midX - s / 2, y: f.midY - s / 2, width: s, height: s), display: true)
        layer?.cornerRadius = s / 2
        layer?.sublayers?.forEach { $0.frame = bounds }
    }
}
