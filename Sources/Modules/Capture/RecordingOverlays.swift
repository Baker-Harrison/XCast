import AppKit
import XCastKit
import SwiftUI
import AVFoundation
import ScreenCaptureKit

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
        CaptureChrome.mark(self)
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
            self.ripple(right: e.type == .rightMouseDown)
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
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            circle.removeFromSuperlayer()
        }
    }

    func stop() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
    }
}

final class KeystrokeHUD: NSPanel {
    private var monitor: Any?
    private let label = NSTextField(labelWithString: "")
    private let box = NSVisualEffectView()
    private var hideWork: Task<Void, Never>?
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
            self?.show(e)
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
        hideWork = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled else { return }
            await NSAnimationContext.runAnimationGroup { $0.duration = 0.3; self?.animator().alphaValue = 0 }
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        orderOut(nil)
    }
}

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
