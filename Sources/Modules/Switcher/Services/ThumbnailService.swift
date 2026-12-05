import AppKit
import ScreenCaptureKit
import XCastKit

@MainActor
final class ThumbnailService {
    private unowned let windowManager: WindowManager
    private let context: ModuleContext

    private var scWindows: [CGWindowID: SCWindow] = [:]
    private var contentDate = Date.distantPast
    private var inFlight = Set<CGWindowID>()
    private var backgroundTimer: Timer?
    var onThumbnail: ((CGWindowID) -> Void)?

    private static let maxConcurrentCaptures = 4

    init(windows: WindowManager, context: ModuleContext) {
        windowManager = windows
        self.context = context
    }

    func purgeThumbnails(includeMinimized: Bool = false) {
        for w in windowManager.windows.values where includeMinimized || !w.isMinimized {
            w.thumbnail = nil
            w.thumbnailDate = nil
        }
    }

    func purgeCaches(includeMinimized: Bool = false) {
        purgeThumbnails(includeMinimized: includeMinimized)
        scWindows.removeAll()
        contentDate = .distantPast
    }

    func forget(_ wid: CGWindowID) { scWindows.removeValue(forKey: wid) }

    func setBackgroundCapture(_ enabled: Bool) {
        backgroundTimer?.invalidate()
        backgroundTimer = nil
        guard enabled else { return }
        backgroundTimer = MainThread.repeating(every: 10, tolerance: 3) { [weak self] in
            guard let self, self.context.isGranted(.screenRecording), !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
            let visible = self.windowManager.windows.values.filter { !$0.isMinimized && $0.isOnVisibleSpace && !$0.app.isHidden }
            self.capture(Array(visible), maxPixelHeight: Self.defaultPixelHeight, maxAge: 9)
        }
    }

    static var defaultPixelHeight: CGFloat {
        let screen = NSScreen.main
        return (screen?.visibleFrame.height ?? 900) * 0.21 * (screen?.backingScaleFactor ?? 2)
    }

    func capture(_ windows: [Window], maxPixelHeight: CGFloat, maxAge: TimeInterval = 1) {
        guard context.isGranted(.screenRecording) else { return }
        let now = Date()
        let targets = windows.filter { w in
            guard !w.isWindowless, !w.isMinimized, !w.app.isHidden, !inFlight.contains(w.windowId) else { return false }
            guard w.thumbnail != nil, let date = w.thumbnailDate else { return true }
            return now.timeIntervalSince(date) > maxAge || w.thumbnailMaxHeight < maxPixelHeight
        }
        guard !targets.isEmpty else { return }
        targets.forEach { inFlight.insert($0.windowId) }
        let needsContent = targets.contains { scWindows[$0.windowId] == nil } && now.timeIntervalSince(contentDate) > 1
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        Task {
            if needsContent { await self.reloadContent() }
            var jobs: [(Window, CGSize)] = []
            for w in targets {
                guard let scw = self.scWindows[w.windowId] else { self.inFlight.remove(w.windowId); continue }
                let size = Self.pixelSize(for: w.frame.width > 0 ? w.frame.size : scw.frame.size, maxHeight: maxPixelHeight, scale: scale)
                jobs.append((w, size))
            }
            let byId = Dictionary(uniqueKeysWithValues: jobs.map { ($0.0.windowId, $0.0) })
            let queue = jobs.map { ($0.0.windowId, $0.1) }
            await withTaskGroup(of: (CGWindowID, CGImage?).self) { group in
                var nextIndex = 0
                let initial = min(Self.maxConcurrentCaptures, queue.count)
                while nextIndex < initial {
                    let (wid, size) = queue[nextIndex]
                    nextIndex += 1
                    group.addTask { (wid, await self.captureOne(wid, size: size)) }
                }
                while let (wid, image) = await group.next() {
                    self.inFlight.remove(wid)
                    if let image, let w = byId[wid] {
                        w.thumbnail = image
                        w.thumbnailDate = Date()
                        w.thumbnailMaxHeight = maxPixelHeight
                        self.onThumbnail?(wid)
                    }
                    if nextIndex < queue.count {
                        let (nextWid, nextSize) = queue[nextIndex]
                        nextIndex += 1
                        group.addTask { (nextWid, await self.captureOne(nextWid, size: nextSize)) }
                    }
                }
            }
        }
    }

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

    private static func pixelSize(for size: CGSize, maxHeight: CGFloat, scale: CGFloat) -> CGSize {
        guard size.width > 0, size.height > 0 else { return CGSize(width: maxHeight * 1.6, height: maxHeight) }
        let full = CGSize(width: size.width * scale, height: size.height * scale)
        let ratio = min(1, maxHeight / full.height, maxHeight * 2 / full.width)
        return CGSize(width: max(1, (full.width * ratio).rounded()), height: max(1, (full.height * ratio).rounded()))
    }

    private func captureOne(_ wid: CGWindowID, size: CGSize) async -> CGImage? {
        guard let scw = scWindows[wid] else { return nil }
        return await Self.captureImage(scw, size: size)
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
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
    }
}
