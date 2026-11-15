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
    @Published var systemAudio = Prefs.d.bool(forKey: K.recSystemAudio) { didSet { Prefs.d.set(systemAudio, forKey: K.recSystemAudio) } }
    @Published var mic = Prefs.d.bool(forKey: K.recMic) { didSet { Prefs.d.set(mic, forKey: K.recMic) } }
    @Published var webcam = Prefs.d.bool(forKey: K.recWebcam) { didSet { Prefs.d.set(webcam, forKey: K.recWebcam); RecordingFlow.shared.updateWebcam() } }
    @Published var clicks = Prefs.d.bool(forKey: K.recShowClicks) { didSet { Prefs.d.set(clicks, forKey: K.recShowClicks) } }
    @Published var keys = Prefs.d.bool(forKey: K.recShowKeys) { didSet { Prefs.d.set(keys, forKey: K.recShowKeys) } }
    @Published var cursor = Prefs.d.bool(forKey: K.recShowCursor) { didSet { Prefs.d.set(cursor, forKey: K.recShowCursor) } }
}

@MainActor
final class RecordingFlow {
    static let shared = RecordingFlow()
    let ui = RecordingUIState()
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

    var isRecording: Bool { ui.phase == .recording || ui.phase == .paused }

    func toggle(gif: Bool) {
        if isRecording { Task { await stop() }; return }
        if isActive { cancel(); return }
        guard ScreenCapture.hasPermission() else { Permissions.promptScreenRecording(); return }
        Task { await begin(gif: gif) }
    }

    private func begin(gif: Bool) async {
        guard let o = await SelectionController.select(purpose: .recording) else { return }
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
        let host = NSHostingView(rootView: RecordingControlsView(ui: ui))
        let size = host.fittingSize
        var origin = NSPoint(x: rect.midX - size.width / 2, y: rect.minY - size.height - 12)
        let vf = screen.visibleFrame
        if origin.y < vf.minY + 8 { origin.y = max(rect.minY + 16, vf.minY + 16) }
        origin.x = min(max(origin.x, vf.minX + 8), vf.maxX - size.width - 8)
        let p = NSPanel(contentRect: NSRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = host
        CaptureChrome.mark(p)
        p.orderFrontRegardless()
        controls = p
    }

    func updateWebcam() {
        guard isActive else { return }
        if ui.webcam {
            if webcam == nil {
                Task {
                    guard await AVCaptureDevice.requestAccess(for: .video) else {
                        Toast.show("Camera access denied", symbol: "video.slash.fill")
                        ui.webcam = false
                        return
                    }
                    guard let sel = selection else { return }
                    let rect = sel.screen.cocoaRect(fromLocal: recordRectLocal(sel))
                    let w = WebcamWindow(corner: rect)
                    w.orderFrontRegardless()
                    webcam = w
                    CaptureVisibleWindows.ids.insert(CGWindowID(w.windowNumber))
                }
            }
        } else if let w = webcam {
            CaptureVisibleWindows.ids.remove(CGWindowID(w.windowNumber))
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
                    Toast.show("Microphone access denied", symbol: "mic.slash.fill")
                    ui.mic = false
                    return
                }
            }
            if Prefs.d.bool(forKey: K.recCountdown) {
                ui.phase = .countdown
                controls?.orderOut(nil)
                guard await Countdown.run(seconds: 3, on: sel.screen) else { cancel(); return }
                controls?.orderFrontRegardless()
            }
            if ui.clicks {
                clicks = ClickVisualizer()
                clicks?.ids.forEach { CaptureVisibleWindows.ids.insert($0) }
            }
            if ui.keys {
                if Permissions.ensureAccessibility(reason: "showing keystrokes") {
                    keys = KeystrokeHUD(screen: sel.screen)
                    if let k = keys { CaptureVisibleWindows.ids.insert(CGWindowID(k.windowNumber)) }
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
                Capture.shared.report(error)
                cleanup()
            }
        }
    }

    private func startRecorder(_ sel: SelectionResult) async throws {
        let c = try await ScreenCapture.shareable()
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
            filter = try ScreenCapture.displayFilter(screen.displayID, content: c).0
            sourceRect = rect
            let s = CGFloat(filter.pointPixelScale)
            size = CGSize(width: rect.width * s, height: rect.height * s)
        case .fullscreen:
            let (f, d) = try ScreenCapture.displayFilter(screen.displayID, content: c)
            filter = f
            let s = CGFloat(f.pointPixelScale)
            size = CGSize(width: CGFloat(d.width) * s, height: CGFloat(d.height) * s)
        }
        let r = ScreenRecorder()
        r.onError = { err in
            MainActor.assumeIsolated {
                Capture.shared.report(err)
                Task { await RecordingFlow.shared.stop() }
            }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        let opts = ScreenRecorder.Options(width: Int(size.width), height: Int(size.height), sourceRect: sourceRect,
                                          fps: ui.gif ? max(Prefs.gifFPS * 2, 30) : Prefs.recFPS,
                                          showsCursor: ui.cursor, systemAudio: ui.systemAudio && !ui.gif, microphone: ui.mic && !ui.gif,
                                          quality: Prefs.recQuality)
        try await r.start(filter: filter, options: opts, url: url)
        recorder = r
    }

    /// The UI shows whole seconds, so a 1 Hz timer (with tolerance for wakeup coalescing) is enough.
    private func startTicker() {
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0, repeats: true) { _ in
            MainActor.assumeIsolated { RecordingFlow.shared.tick() }
        }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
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
            timer?.invalidate() // nothing to update while paused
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
            } catch { Capture.shared.report(error); cleanup() }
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
            var item: CaptureItem
            if gif {
                Toast.show("Creating GIF…", symbol: "hourglass", duration: 30)
                let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".gif")
                try await GIFMaker.convertIsolated(video: url, to: out, fps: Prefs.gifFPS, maxWidth: Prefs.gifMaxWidth)
                try? FileManager.default.removeItem(at: url)
                let scale = min(1, CGFloat(Prefs.gifMaxWidth) / size.width)
                item = History.shared.add(movie: out, kind: .gif, size: CGSize(width: size.width * scale, height: size.height * scale))
            } else {
                item = History.shared.add(movie: url, kind: .video, size: size)
            }
            Sound.capture()
            if Prefs.saveToDisk {
                let src = History.shared.url(item)
                try? FileManager.default.createDirectory(at: Prefs.saveDirectory, withIntermediateDirectories: true)
                let dest = FileNamer.unique(dir: Prefs.saveDirectory, base: FileNamer.name(), ext: src.pathExtension)
                if (try? FileManager.default.copyItem(at: src, to: dest)) != nil {
                    item.savedPath = dest.path
                    History.shared.update(item)
                }
            }
            if Prefs.copyToClipboard { Clipboard.copyFile(History.shared.shareURL(item)) }
            Toast.show(gif ? "GIF saved" : "Recording saved", symbol: "checkmark.circle.fill")
            if Prefs.showQuickAccess { QuickAccess.shared.show(item) }
        } catch {
            Capture.shared.report(error)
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
        if let c = clicks { c.ids.forEach { CaptureVisibleWindows.ids.remove($0) }; c.stop() }
        clicks = nil
        if let k = keys { CaptureVisibleWindows.ids.remove(CGWindowID(k.windowNumber)); k.stop() }
        keys = nil
        if let w = webcam { CaptureVisibleWindows.ids.remove(CGWindowID(w.windowNumber)); w.stop(); w.orderOut(nil) }
        webcam = nil
        selection = nil
        isActive = false
        if ui.phase != .finishing { ui.phase = .setup }
        onStateChange?(false)
    }
}

// MARK: - Controls UI

struct RecordingControlsView: View {
    @ObservedObject var ui: RecordingUIState

    var body: some View {
        HStack(spacing: 10) {
            switch ui.phase {
            case .setup, .countdown:
                toggle("speaker.wave.2.fill", "speaker.slash.fill", $ui.systemAudio, "System audio").disabled(ui.gif)
                toggle("mic.fill", "mic.slash.fill", $ui.mic, "Microphone").disabled(ui.gif)
                toggle("video.fill", "video.slash.fill", $ui.webcam, "Webcam overlay")
                toggle("cursorarrow.click.2", "cursorarrow", $ui.clicks, "Highlight clicks")
                toggle("keyboard.fill", "keyboard", $ui.keys, "Show keystrokes")
                toggle("cursorarrow.rays", "cursorarrow.slash", $ui.cursor, "Show cursor")
                Divider().frame(height: 22)
                Picker("", selection: $ui.gif) {
                    Text("Video").tag(false)
                    Text("GIF").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 110)
                Button { RecordingFlow.shared.start() } label: {
                    Label("Record", systemImage: "record.circle").font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                Button { RecordingFlow.shared.cancel() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).help("Cancel")
            case .recording, .paused, .finishing:
                Circle().fill(ui.phase == .recording ? Color.red : Color.orange).frame(width: 10, height: 10)
                Text(formatDuration(ui.elapsed)).font(.system(size: 14, weight: .semibold).monospacedDigit()).frame(width: 52)
                Button { RecordingFlow.shared.togglePause() } label: {
                    Image(systemName: ui.phase == .paused ? "play.fill" : "pause.fill")
                }.buttonStyle(.plain).help(ui.phase == .paused ? "Resume" : "Pause")
                Button { RecordingFlow.shared.restart() } label: { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(.plain).help("Restart")
                Button { RecordingFlow.shared.cancel() } label: { Image(systemName: "trash") }
                    .buttonStyle(.plain).help("Discard")
                Button { Task { await RecordingFlow.shared.stop() } } label: {
                    Label("Stop", systemImage: "stop.fill").font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(.borderedProminent).tint(.red)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.1)))
        .fixedSize()
    }

    func toggle(_ on: String, _ off: String, _ b: Binding<Bool>, _ help: String) -> some View {
        Button { b.wrappedValue.toggle() } label: {
            Image(systemName: b.wrappedValue ? on : off)
                .font(.system(size: 14))
                .frame(width: 28, height: 26)
                .foregroundStyle(b.wrappedValue ? Color.accentColor : Color.secondary)
                .background(RoundedRectangle(cornerRadius: 6).fill(b.wrappedValue ? Color.accentColor.opacity(0.15) : .clear))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Border

final class BorderWindow: NSPanel {
    private let shape = CAShapeLayer()

    init(rect: CGRect) {
        let r = rect.insetBy(dx: -3, dy: -3)
        super.init(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        ignoresMouseEvents = true
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        MainActor.assumeIsolated { CaptureChrome.mark(self) }
        let v = NSView(frame: NSRect(origin: .zero, size: r.size))
        v.wantsLayer = true
        shape.path = CGPath(rect: v.bounds.insetBy(dx: 1.5, dy: 1.5), transform: nil)
        shape.fillColor = nil
        shape.lineWidth = 2
        shape.lineDashPattern = [6, 4]
        shape.strokeColor = NSColor.white.withAlphaComponent(0.9).cgColor
        v.layer?.addSublayer(shape)
        contentView = v
    }

    func setRecording(_ on: Bool) {
        shape.strokeColor = (on ? NSColor.systemRed : NSColor.white).withAlphaComponent(0.9).cgColor
        shape.lineDashPattern = on ? nil : [6, 4]
    }
}

// MARK: - Click visualizer

@MainActor
final class ClickVisualizer {
    private var windows: [NSWindow] = []
    private var monitors: [Any] = []
    var ids: [CGWindowID] { windows.map { CGWindowID($0.windowNumber) } }

    init() {
        for s in NSScreen.screens {
            let w = NSWindow(contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.setFrame(s.frame, display: false)
            w.level = .screenSaver
            w.isOpaque = false
            w.backgroundColor = .clear
            w.ignoresMouseEvents = true
            w.hasShadow = false
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            let v = NSView(frame: NSRect(origin: .zero, size: s.frame.size))
            v.wantsLayer = true
            w.contentView = v
            w.orderFrontRegardless()
            windows.append(w)
        }
        let handler: (NSEvent) -> Void = { e in
            MainActor.assumeIsolated { self.ripple(right: e.type == .rightMouseDown) }
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: handler) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { e in handler(e); return e }) { monitors.append(m) }
    }

    func ripple(right: Bool) {
        let p = NSEvent.mouseLocation
        guard let w = windows.first(where: { NSMouseInRect(p, $0.frame, false) }), let layer = w.contentView?.layer else { return }
        let local = CGPoint(x: p.x - w.frame.minX, y: p.y - w.frame.minY)
        let size: CGFloat = 44
        let circle = CAShapeLayer()
        circle.frame = CGRect(x: local.x - size / 2, y: local.y - size / 2, width: size, height: size)
        circle.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: size, height: size), transform: nil)
        let color = right ? NSColor.systemBlue : NSColor.systemYellow
        circle.fillColor = color.withAlphaComponent(0.35).cgColor
        circle.strokeColor = color.cgColor
        circle.lineWidth = 3
        layer.addSublayer(circle)
        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 0.4
        scale.toValue = 1.3
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        let g = CAAnimationGroup()
        g.animations = [scale, fade]
        g.duration = 0.55
        g.timingFunction = CAMediaTimingFunction(name: .easeOut)
        g.fillMode = .forwards
        g.isRemovedOnCompletion = false
        circle.add(g, forKey: "ripple")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { circle.removeFromSuperlayer() }
    }

    func stop() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
    }
}

// MARK: - Keystroke HUD

final class KeystrokeHUD: NSPanel {
    private var monitor: Any?
    private let label = NSTextField(labelWithString: "")
    private let box = NSVisualEffectView()
    private var hideWork: DispatchWorkItem?
    private let screenRef: NSScreen

    init(screen: NSScreen) {
        screenRef = screen
        super.init(contentRect: NSRect(x: 0, y: 0, width: 300, height: 64), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        box.material = .hudWindow
        box.state = .active
        box.wantsLayer = true
        box.layer?.cornerRadius = 14
        box.layer?.masksToBounds = true
        label.font = .systemFont(ofSize: 28, weight: .semibold)
        label.textColor = .white
        label.alignment = .center
        box.addSubview(label)
        contentView = box
        alphaValue = 0
        orderFrontRegardless()
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
            MainActor.assumeIsolated { self?.show(e) }
        }
    }

    @MainActor func show(_ e: NSEvent) {
        var s = ""
        let f = e.modifierFlags
        if f.contains(.control) { s += "⌃" }
        if f.contains(.option) { s += "⌥" }
        if f.contains(.shift) { s += "⇧" }
        if f.contains(.command) { s += "⌘" }
        s += Hotkey.keyName(UInt32(e.keyCode))
        label.stringValue = s
        let size = label.fittingSize
        let w = max(80, size.width + 40), h: CGFloat = 60
        let vf = screenRef.frame
        setFrame(NSRect(x: vf.midX - w / 2, y: vf.minY + 70, width: w, height: h), display: true)
        box.frame = NSRect(x: 0, y: 0, width: w, height: h)
        label.frame = NSRect(x: 0, y: (h - size.height) / 2, width: w, height: size.height)
        alphaValue = 1
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            NSAnimationContext.runAnimationGroup { $0.duration = 0.3; self?.animator().alphaValue = 0 }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        orderOut(nil)
    }
}

// MARK: - Webcam

final class WebcamWindow: NSPanel {
    private let session = AVCaptureSession()

    init(corner rect: CGRect) {
        let size: CGFloat = 180
        let origin = NSPoint(x: rect.maxX - size - 24, y: rect.minY + 24)
        super.init(contentRect: NSRect(origin: origin, size: NSSize(width: size, height: size)), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let v = WebcamView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        v.wantsLayer = true
        v.layer?.cornerRadius = size / 2
        v.layer?.masksToBounds = true
        v.layer?.borderColor = NSColor.white.cgColor
        v.layer?.borderWidth = 3
        v.layer?.backgroundColor = NSColor.black.cgColor
        if let dev = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: dev), session.canAddInput(input) {
            // The bubble is at most ~500 pt; 720p (instead of the default 1080p+) cuts camera, ISP and
            // compositing work by more than half with no visible difference at this size.
            session.beginConfiguration()
            if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
            session.addInput(input)
            session.commitConfiguration()
            let pl = AVCaptureVideoPreviewLayer(session: session)
            pl.videoGravity = .resizeAspectFill
            pl.frame = v.bounds
            pl.connection?.automaticallyAdjustsVideoMirroring = false
            pl.connection?.isVideoMirrored = true
            v.layer?.addSublayer(pl)
            let s = session
            DispatchQueue.global().async { s.startRunning() }
        }
        contentView = v
    }

    func stop() {
        let s = session
        DispatchQueue.global().async { s.stopRunning() }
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
