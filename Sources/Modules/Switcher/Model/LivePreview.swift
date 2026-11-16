import AppKit
import XCastKit
import ScreenCaptureKit
import Synchronization

/// Streams live frames of the selected window for the "Preview selected window" overlay.
///
/// Performance notes:
/// - Only ONE stream exists, and only while the switcher is open with previews enabled.
/// - Changing selection retargets the existing stream (`updateContentFilter`) instead of tearing it down;
///   retargeting is debounced so fast Tab-cycling doesn't thrash the capture pipeline.
/// - Frames are IOSurfaces handed straight to a CALayer (zero-copy). ScreenCaptureKit only emits
///   frames when the window's content actually changes, and the rate is capped.
@MainActor
final class LivePreview: NSObject, SCStreamOutput, SCStreamDelegate {
    static let shared = LivePreview()

    /// Called on the main thread with each new frame for `currentWindowId`.
    var onFrame: ((IOSurface, CGWindowID) -> Void)?

    private let queue = DispatchQueue(label: "live.preview.frames", qos: .userInteractive)
    private var stream: SCStream?
    private var pending: Task<Void, Never>?
    private var targetId: CGWindowID?
    private let acceptedId = Mutex<CGWindowID?>(nil)
    private var generation = 0

    private static let maxFPS: Int32 = 60
    private static let retargetDelay: TimeInterval = 0.12

    func show(_ w: Window) {
        guard ThumbnailService.hasPermission, !w.isWindowless, !w.isMinimized, !w.app.isHidden, w.isOnVisibleSpace else {
            stop()
            return
        }
        guard w.windowId != targetId else { return }
        targetId = w.windowId
        setAccepted(nil)
        pending?.cancel()
        let delay = stream == nil ? 0 : Self.retargetDelay
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.retarget(to: w)
        }
    }

    func stop() {
        pending?.cancel()
        pending = nil
        targetId = nil
        setAccepted(nil)
        generation += 1
        guard let s = stream else { return }
        stream = nil
        Task { try? await s.stopCapture() }
    }

    private func retarget(to w: Window) {
        generation += 1
        let gen = generation
        let wid = w.windowId
        Task { @MainActor in
            guard let scWindow = await ThumbnailService.shared.scWindow(for: wid), gen == self.generation else { return }
            let filter = SCContentFilter(desktopIndependentWindow: scWindow)
            let config = Self.configuration(for: scWindow)
            do {
                if let s = self.stream {
                    try await s.updateConfiguration(config)
                    try await s.updateContentFilter(filter)
                } else {
                    let s = SCStream(filter: filter, configuration: config, delegate: self)
                    try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.queue)
                    self.stream = s
                    try await s.startCapture()
                }
                if gen == self.generation { self.setAccepted(wid) }
            } catch {
                NSLog("Live preview failed: \(error)")
                if gen == self.generation { self.stop() }
            }
        }
    }

    private static func configuration(for window: SCWindow) -> SCStreamConfiguration {
        let scale = NSScreen.screens.first { $0.frame.intersects(window.frame) }?.backingScaleFactor ?? 2
        let cfg = SCStreamConfiguration()
        cfg.width = max(2, Int(window.frame.width * scale))
        cfg.height = max(2, Int(window.frame.height * scale))
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: maxFPS)
        cfg.queueDepth = 3
        cfg.pixelFormat = kCVPixelFormatType_32BGRA
        cfg.showsCursor = false
        cfg.capturesAudio = false
        cfg.ignoreShadowsSingleWindow = true
        cfg.scalesToFit = true
        return cfg
    }

    private func setAccepted(_ id: CGWindowID?) {
        acceptedId.withLock { $0 = id }
    }

    // MARK: SCStreamOutput

    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid else { return }
        // Skip idle/blank frames: only complete frames carry new pixels.
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let rawStatus = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: rawStatus) == .complete,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let surfaceRef = CVPixelBufferGetIOSurface(pixelBuffer)?.takeUnretainedValue() else { return }
        guard let wid = acceptedId.withLock({ $0 }) else { return }
        let surface = unsafeBitCast(surfaceRef, to: IOSurface.self)
        Task { @MainActor [weak self] in
            guard let self, self.targetId == wid else { return }
            self.onFrame?(surface, wid)
        }
    }

    // MARK: SCStreamDelegate

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        let stopped = ObjectIdentifier(stream)
        Task { @MainActor [weak self] in
            guard let self, let current = self.stream, ObjectIdentifier(current) == stopped else { return }
            self.stream = nil
            self.targetId = nil
            self.setAccepted(nil)
        }
    }
}
