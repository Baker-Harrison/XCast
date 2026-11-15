import AppKit
import ScreenCaptureKit

/// Captures window thumbnails with ScreenCaptureKit and caches them per window id.
///
/// Efficiency: thumbnails are captured at the pixel size the switcher actually draws, recently captured
/// ones are reused, and the (expensive) shareable-content query only runs when a window isn't cached yet.
final class ThumbnailService {
    static let shared = ThumbnailService()

    private var scWindows: [CGWindowID: SCWindow] = [:]
    private var contentDate = Date.distantPast
    private var inFlight = Set<CGWindowID>()
    private var backgroundTimer: Timer?
    var onThumbnail: ((CGWindowID) -> Void)?

    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    func forget(_ wid: CGWindowID) { scWindows.removeValue(forKey: wid) }

    func setBackgroundCapture(_ enabled: Bool) {
        backgroundTimer?.invalidate()
        backgroundTimer = nil
        guard enabled else { return }
        let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in
            guard let self, Self.hasPermission else { return }
            let visible = WindowManager.shared.windows.values.filter { !$0.isMinimized && $0.isOnVisibleSpace && !$0.app.isHidden }
            self.capture(Array(visible), maxPixelHeight: Self.defaultPixelHeight, maxAge: 9)
        }
        timer.tolerance = 3
        RunLoop.main.add(timer, forMode: .common)
        backgroundTimer = timer
    }

    /// Thumbnail height (pixels) for the largest switcher size on the main screen.
    static var defaultPixelHeight: CGFloat {
        let screen = NSScreen.main
        return (screen?.visibleFrame.height ?? 900) * 0.21 * (screen?.backingScaleFactor ?? 2)
    }

    /// Capture the given windows at up to `maxPixelHeight` tall. Thumbnails younger than `maxAge` seconds
    /// (and big enough) are kept. Results arrive asynchronously through `onThumbnail` (main thread).
    func capture(_ windows: [Window], maxPixelHeight: CGFloat, maxAge: TimeInterval = 1) {
        guard Self.hasPermission else { return }
        let now = Date()
        let targets = windows.filter { w in
            guard !w.isWindowless, !w.isMinimized, !w.app.isHidden, !inFlight.contains(w.windowId) else { return false }
            guard w.thumbnail != nil, let date = w.thumbnailDate else { return true }
            return now.timeIntervalSince(date) > maxAge || w.thumbnailMaxHeight < maxPixelHeight
        }
        guard !targets.isEmpty else { return }
        targets.forEach { inFlight.insert($0.windowId) }
        let needsContent = targets.contains { scWindows[$0.windowId] == nil } && now.timeIntervalSince(contentDate) > 1
        Task { @MainActor in
            if needsContent { await self.reloadContent() }
            await withTaskGroup(of: Void.self) { group in
                for w in targets {
                    guard let scw = self.scWindows[w.windowId] else { self.inFlight.remove(w.windowId); continue }
                    let size = Self.pixelSize(for: w.frame.width > 0 ? w.frame.size : scw.frame.size, maxHeight: maxPixelHeight)
                    group.addTask {
                        let image = await Self.captureImage(scw, size: size)
                        await MainActor.run {
                            self.inFlight.remove(w.windowId)
                            // Windows on other Spaces come back blank/nil; keep the last good thumbnail.
                            if let image {
                                w.thumbnail = image
                                w.thumbnailDate = Date()
                                w.thumbnailMaxHeight = maxPixelHeight
                                self.onThumbnail?(w.windowId)
                            }
                        }
                    }
                }
            }
        }
    }

    /// Cached SCWindow for a window id, refreshing shareable content if it's missing.
    func scWindow(for wid: CGWindowID) async -> SCWindow? {
        if let w = scWindows[wid] { return w }
        await reloadContent()
        return scWindows[wid]
    }

    private func reloadContent() async {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            var map: [CGWindowID: SCWindow] = [:]
            for w in content.windows where w.windowLayer == 0 { map[w.windowID] = w }
            scWindows = map
            contentDate = Date()
        } catch {
            NSLog("SCShareableContent failed: \(error)")
        }
    }

    /// Pixel size that fits `maxHeight` tall and at most twice as wide (the switcher's widest cell).
    private static func pixelSize(for size: CGSize, maxHeight: CGFloat) -> CGSize {
        guard size.width > 0, size.height > 0 else { return CGSize(width: maxHeight * 1.6, height: maxHeight) }
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let full = CGSize(width: size.width * scale, height: size.height * scale)
        let ratio = min(1, maxHeight / full.height, maxHeight * 2 / full.width)
        return CGSize(width: max(1, (full.width * ratio).rounded()), height: max(1, (full.height * ratio).rounded()))
    }

    private static func captureImage(_ window: SCWindow, size: CGSize) async -> CGImage? {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let cfg = SCStreamConfiguration()
        cfg.width = Int(size.width)
        cfg.height = Int(size.height)
        cfg.showsCursor = false
        cfg.scalesToFit = true
        cfg.ignoreShadowsSingleWindow = true
        cfg.capturesAudio = false
        do {
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
        } catch {
            return nil
        }
    }
}
