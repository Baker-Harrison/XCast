import AppKit
import ScreenCaptureKit
import XCastKit

struct WindowInfo: Sendable { let id: CGWindowID, frame: CGRect, owner: String, title: String }

@MainActor
final class ScreenCapture {
    unowned let services: CaptureServices
    private var prefetchTask: Task<Void, Never>?, prefetchDate: Date?, prefetched: SCShareableContent?
    init(services: CaptureServices) { self.services = services }

    func shareable() async throws -> SCShareableContent { try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) }
    func prefetchShareable() { clearPrefetch(); prefetchDate = Date(); prefetchTask = Task { [weak self] in self?.prefetched = try? await self?.shareable() } }
    func clearPrefetch() { prefetchTask?.cancel(); prefetchTask = nil; prefetchDate = nil; prefetched = nil }

    private func shareableForScreenshot() async throws -> SCShareableContent {
        if let d = prefetchDate, let t = prefetchTask {
            prefetchDate = nil; prefetchTask = nil; await t.value
            if Date().timeIntervalSince(d) < 30, let c = prefetched { prefetched = nil; return c }
        }
        return try await shareable()
    }

    func displayFilter(_ displayID: CGDirectDisplayID, content c: SCShareableContent) throws -> (SCContentFilter, SCDisplay) {
        guard let display = c.displays.first(where: { $0.displayID == displayID }) ?? c.displays.first else { throw CaptureError.noDisplay }
        let pid = ProcessInfo.processInfo.processIdentifier, chrome = CaptureChrome.windowNumbers()
        let own = c.applications.filter { $0.processID == pid }
        let vis = c.windows.filter { $0.owningApplication?.processID == pid && (services.visibleWindowIDs.contains($0.windowID) || !chrome.contains($0.windowID)) }
        return (SCContentFilter(display: display, excludingApplications: own, exceptingWindows: vis), display)
    }

    private static func displayConfig(display: SCDisplay, sourceRect: CGRect?, scale: CGFloat, showCursor: Bool) -> SCStreamConfiguration {
        let full = CGRect(x: 0, y: 0, width: display.width, height: display.height), rect = (sourceRect ?? full).intersection(full)
        let cfg = SCStreamConfiguration()
        if sourceRect != nil { cfg.sourceRect = rect }
        cfg.width = max(1, Int((rect.width * scale).rounded())); cfg.height = max(1, Int((rect.height * scale).rounded()))
        cfg.showsCursor = showCursor; cfg.captureResolution = .best; cfg.colorSpaceName = CGColorSpace.sRGB
        return cfg
    }

    func captureDisplay(_ displayID: CGDirectDisplayID, sourceRect: CGRect? = nil, showCursor: Bool? = nil) async throws -> CGImage {
        let (filter, display) = try displayFilter(displayID, content: try await shareableForScreenshot())
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: Self.displayConfig(display: display, sourceRect: sourceRect, scale: CGFloat(filter.pointPixelScale), showCursor: showCursor ?? services.config.captureCursor))
    }

    func makeRegionCapturer(displayID: CGDirectDisplayID, rect: CGRect) async throws -> @MainActor () async throws -> CGImage {
        let (filter, display) = try displayFilter(displayID, content: try await shareable())
        let cfg = Self.displayConfig(display: display, sourceRect: rect, scale: CGFloat(filter.pointPixelScale), showCursor: false)
        return { try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg) }
    }

    func captureWindow(_ id: CGWindowID, shadow: Bool? = nil) async throws -> CGImage {
        let c = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        guard let w = c.windows.first(where: { $0.windowID == id }) else { throw CaptureError.noWindow }
        let filter = SCContentFilter(desktopIndependentWindow: w), scale = CGFloat(filter.pointPixelScale), cfg = SCStreamConfiguration()
        cfg.width = Int(filter.contentRect.width * scale); cfg.height = Int(filter.contentRect.height * scale)
        cfg.showsCursor = false; cfg.captureResolution = .best; cfg.shouldBeOpaque = false
        cfg.ignoreShadowsSingleWindow = !(shadow ?? services.config.windowShadow); cfg.colorSpaceName = CGColorSpace.sRGB
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
    }

    func onScreenWindows() -> [WindowInfo] {
        let pid = ProcessInfo.processInfo.processIdentifier, chrome = CaptureChrome.windowNumbers(), topLevel = Int(CGWindowLevelForKey(.dockWindow))
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        return list.compactMap { d in
            guard let layer = d[kCGWindowLayer as String] as? Int, layer >= 0, layer < topLevel,
                  let ownerPID = d[kCGWindowOwnerPID as String] as? Int32, let num = d[kCGWindowNumber as String] as? UInt32,
                  ownerPID != pid || !chrome.contains(num),
                  let bd = d[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bd),
                  frame.width > 40, frame.height > 30, (d[kCGWindowAlpha as String] as? Double ?? 1) >= 0.05, (d[kCGWindowSharingState as String] as? Int ?? 1) != 0 else { return nil }
            if layer != 0, NSScreen.screens.contains(where: { let g = $0.cgGlobalRect(fromLocal: CGRect(origin: .zero, size: $0.frame.size)), h = frame.intersection(g); return h.width >= g.width * 0.95 && h.height >= g.height * 0.95 }) { return nil }
            return WindowInfo(id: num, frame: frame, owner: d[kCGWindowOwnerName as String] as? String ?? "", title: d[kCGWindowName as String] as? String ?? "")
        }
    }
}
