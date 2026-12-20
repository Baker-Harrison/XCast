import AppKit
import AVFoundation
import SwiftUI
import XCastKit

struct RecordingControlsView: View {
    @ObservedObject var flow: RecordingFlow
    @ObservedObject var settings: SettingsStore<CaptureSettings>

    var body: some View {
        HStack(spacing: 10) {
            switch flow.phase {
            case .setup, .countdown:
                toggle("speaker.wave.2.fill", "speaker.slash.fill", $settings.value.recSystemAudio, "System audio").disabled(flow.gif)
                toggle("mic.fill", "mic.slash.fill", $settings.value.recMic, "Microphone").disabled(flow.gif)
                toggle("video.fill", "video.slash.fill", $settings.value.recWebcam, "Webcam overlay")
                toggle("cursorarrow.click.2", "cursorarrow", $settings.value.recShowClicks, "Highlight clicks")
                toggle("keyboard.fill", "keyboard", $settings.value.recShowKeys, "Show keystrokes")
                toggle("cursorarrow.rays", "cursorarrow.slash", $settings.value.recShowCursor, "Show cursor")
                Divider().frame(height: 22)
                Picker("", selection: $flow.gif) { Text("Video").tag(false); Text("GIF").tag(true) }.pickerStyle(.segmented).frame(width: 110)
                Button { flow.start() } label: { Label("Record", systemImage: "record.circle").font(.system(size: 13, weight: .semibold)) }.buttonStyle(.borderedProminent).tint(.red)
                Button { flow.cancel() } label: { Image(systemName: "xmark") }.buttonStyle(.plain).help("Cancel")
            case .recording, .paused, .finishing:
                Circle().fill(flow.phase == .recording ? Color.red : Color.orange).frame(width: 10, height: 10)
                Text(flow.elapsedString).font(.system(size: 14, weight: .semibold).monospacedDigit()).frame(width: 52)
                Button { flow.togglePause() } label: { Image(systemName: flow.phase == .paused ? "play.fill" : "pause.fill") }.buttonStyle(.plain).help(flow.phase == .paused ? "Resume" : "Pause")
                Button { flow.restart() } label: { Image(systemName: "arrow.counterclockwise") }.buttonStyle(.plain).help("Restart")
                Button { flow.cancel() } label: { Image(systemName: "trash") }.buttonStyle(.plain).help("Discard")
                Button { Task { await flow.stop() } } label: { Label("Stop", systemImage: "stop.fill").font(.system(size: 13, weight: .semibold)) }.buttonStyle(.borderedProminent).tint(.red)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.1)))
        .fixedSize()
        .onChange(of: settings.value.recWebcam) { _, _ in flow.updateWebcam() }
    }

    private func toggle(_ on: String, _ off: String, _ b: Binding<Bool>, _ help: String) -> some View {
        Button { b.wrappedValue.toggle() } label: {
            Image(systemName: b.wrappedValue ? on : off).font(.system(size: 14)).frame(width: 28, height: 26)
                .foregroundStyle(b.wrappedValue ? Color.accentColor : Color.secondary)
                .background(RoundedRectangle(cornerRadius: 6).fill(b.wrappedValue ? Color.accentColor.opacity(0.15) : .clear))
        }.buttonStyle(.plain).help(help)
    }
}

@MainActor
final class BorderWindow {
    private let panel: NSPanel, shape = CAShapeLayer()

    init(rect: CGRect) {
        let r = rect.insetBy(dx: -3, dy: -3), v = NSView(frame: NSRect(origin: .zero, size: r.size)); v.wantsLayer = true
        shape.path = CGPath(rect: v.bounds.insetBy(dx: 1.5, dy: 1.5), transform: nil)
        shape.fillColor = nil; shape.lineWidth = 2; shape.lineDashPattern = [6, 4]
        shape.strokeColor = NSColor.white.withAlphaComponent(0.9).cgColor
        v.layer?.addSublayer(shape)
        panel = NSPanel.floating(frame: r, content: v, hasShadow: false, ignoresMouseEvents: true, isCaptureChrome: true)
    }

    func orderFrontRegardless() { panel.orderFrontRegardless() }
    func orderOut(_ sender: Any?) { panel.orderOut(sender) }
    func setRecording(_ on: Bool) { shape.strokeColor = (on ? NSColor.systemRed : NSColor.white).withAlphaComponent(0.9).cgColor; shape.lineDashPattern = on ? nil : [6, 4] }
}

@MainActor
final class ClickVisualizer {
    private var windows: [NSPanel] = [], monitors: [Any] = []
    var ids: [CGWindowID] { windows.map { CGWindowID($0.windowNumber) } }

    init() {
        for s in NSScreen.screens {
            let v = NSView(frame: NSRect(origin: .zero, size: s.frame.size)); v.wantsLayer = true
            let w = NSPanel.floating(frame: s.frame, content: v, level: .screenSaver, collectionBehavior: [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary], hasShadow: false, ignoresMouseEvents: true)
            w.setFrame(s.frame, display: false); w.orderFrontRegardless(); windows.append(w)
        }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] e in self?.ripple(right: e.type == .rightMouseDown) }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in self?.ripple(right: e.type == .rightMouseDown); return e }) { monitors.append(m) }
    }

    private func ripple(right: Bool) {
        let p = NSEvent.mouseLocation
        guard let w = windows.first(where: { NSMouseInRect(p, $0.frame, false) }), let layer = w.contentView?.layer else { return }
        let circle = CAShapeLayer(), size: CGFloat = 44, color = right ? NSColor.systemBlue : NSColor.systemYellow
        circle.frame = CGRect(x: p.x - w.frame.minX - 22, y: p.y - w.frame.minY - 22, width: size, height: size)
        circle.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: size, height: size), transform: nil)
        circle.fillColor = color.withAlphaComponent(0.35).cgColor; circle.strokeColor = color.cgColor; circle.lineWidth = 3
        layer.addSublayer(circle)
        let scale = CABasicAnimation(keyPath: "transform.scale"); scale.fromValue = 0.4; scale.toValue = 1.3
        let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = 1; fade.toValue = 0
        let g = CAAnimationGroup(); g.animations = [scale, fade]; g.duration = 0.55; g.timingFunction = CAMediaTimingFunction(name: .easeOut); g.fillMode = .forwards; g.isRemovedOnCompletion = false
        circle.add(g, forKey: "ripple")
        Task { try? await Task.sleep(for: .milliseconds(600)); circle.removeFromSuperlayer() }
    }

    func stop() { monitors.forEach(NSEvent.removeMonitor); monitors.removeAll(); windows.forEach { $0.orderOut(nil) }; windows.removeAll() }
}

@MainActor
final class KeystrokeHUD {
    private let panel: NSPanel, label = NSTextField(labelWithString: ""), box = NSVisualEffectView(), screenRef: NSScreen
    private var monitor: Any?, hideWork: Task<Void, Never>?
    var windowNumber: Int { panel.windowNumber }

    init(screen: NSScreen) {
        screenRef = screen
        box.material = .hudWindow; box.state = .active; box.wantsLayer = true; box.layer?.cornerRadius = 14; box.layer?.masksToBounds = true
        label.font = .systemFont(ofSize: 28, weight: .semibold); label.textColor = .white; label.alignment = .center; box.addSubview(label)
        panel = NSPanel.floating(frame: NSRect(x: 0, y: 0, width: 300, height: 64), content: box, level: .screenSaver, ignoresMouseEvents: true)
        panel.alphaValue = 0; panel.orderFrontRegardless()
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in self?.show(e) }
    }

    private func show(_ e: NSEvent) {
        label.stringValue = e.modifierFlags.symbols() + KeyNames.name(for: Int(e.keyCode), asciiLayout: true)
        let size = label.fittingSize, w = max(80, size.width + 40), h: CGFloat = 60, vf = screenRef.frame
        panel.setFrame(NSRect(x: vf.midX - w / 2, y: vf.minY + 70, width: w, height: h), display: true)
        box.frame = NSRect(x: 0, y: 0, width: w, height: h); label.frame = NSRect(x: 0, y: (h - size.height) / 2, width: w, height: size.height)
        panel.alphaValue = 1; hideWork?.cancel()
        hideWork = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled, let self else { return }
            NSAnimationContext.animate(duration: 0.3) { self.panel.animator().alphaValue = 0 }
        }
    }

    func stop() { hideWork?.cancel(); if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil; panel.orderOut(nil) }
}

@MainActor
final class WebcamWindow {
    private let panel: NSPanel, session = AVCaptureSession()
    var windowNumber: Int { panel.windowNumber }
    func orderFrontRegardless() { panel.orderFrontRegardless() }
    func orderOut(_ sender: Any?) { panel.orderOut(sender) }

    init(corner rect: CGRect) {
        let size: CGFloat = 180, v = WebcamView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        v.wantsLayer = true; v.layer?.cornerRadius = size / 2; v.layer?.masksToBounds = true
        v.layer?.borderColor = NSColor.white.cgColor; v.layer?.borderWidth = 3; v.layer?.backgroundColor = NSColor.black.cgColor
        if let dev = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: dev), session.canAddInput(input) {
            session.beginConfiguration()
            if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
            session.addInput(input); session.commitConfiguration()
            let pl = AVCaptureVideoPreviewLayer(session: session)
            pl.videoGravity = .resizeAspectFill; pl.frame = v.bounds
            pl.connection?.automaticallyAdjustsVideoMirroring = false; pl.connection?.isVideoMirrored = true
            v.layer?.addSublayer(pl)
            let s = session; DispatchQueue.global().async { s.startRunning() }
        }
        panel = NSPanel.floating(frame: NSRect(origin: NSPoint(x: rect.maxX - size - 24, y: rect.minY + 24), size: NSSize(width: size, height: size)),
                                 content: v, level: .floating, movableByBackground: true)
    }

    func stop() { let s = session; DispatchQueue.global().async { s.stopRunning() } }
}

private final class WebcamView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func scrollWheel(with e: NSEvent) {
        guard let w = window else { return }
        let f = w.frame, s = min(max(f.width * (e.scrollingDeltaY > 0 ? 1.05 : 1 / 1.05), 100), 500)
        w.setFrame(NSRect(x: f.midX - s / 2, y: f.midY - s / 2, width: s, height: s), display: true)
        layer?.cornerRadius = s / 2; layer?.sublayers?.forEach { $0.frame = bounds }
    }
}
