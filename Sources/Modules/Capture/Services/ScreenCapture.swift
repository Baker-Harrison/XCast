import AppKit
import ScreenCaptureKit
import XCastKit

struct WindowInfo: Sendable {
    let id: CGWindowID
    let frame: CGRect
    let owner: String
    let title: String
}

@MainActor
final class ScreenCapture {
    unowned let services: CaptureServices
    private var prefetchStarted: Date?
    private var prefetchTask: Task<Void, Never>?
    private var prefetchedContent: SCShareableContent?

    init(services: CaptureServices) { self.services = services }

    func shareable() async throws -> SCShareableContent {
        try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    }

    func prefetchShareable() {
        clearPrefetch()
        prefetchStarted = Date()
        prefetchTask = Task { [weak self] in
            guard let self else { return }
            self.prefetchedContent = try? await self.shareable()
        }
    }

    func clearPrefetch() {
        prefetchTask?.cancel()
        prefetchTask = nil
        prefetchStarted = nil
        prefetchedContent = nil
    }

    private func shareableForScreenshot() async throws -> SCShareableContent {
        if let started = prefetchStarted, let task = prefetchTask {
            prefetchStarted = nil
            prefetchTask = nil
            await task.value
            if Date().timeIntervalSince(started) < 30, let content = prefetchedContent {
                prefetchedContent = nil
                return content
            }
        }
        return try await shareable()
    }

    func displayFilter(_ displayID: CGDirectDisplayID, content c: SCShareableContent, extraVisible: Set<CGWindowID> = []) throws -> (SCContentFilter, SCDisplay) {
        guard let display = c.displays.first(where: { $0.displayID == displayID }) ?? c.displays.first else { throw CaptureError.noDisplay }
        let pid = ProcessInfo.processInfo.processIdentifier
        let ownApps = c.applications.filter { $0.processID == pid }
        let chrome = CaptureChrome.windowNumbers()
        let forced = services.visibleWindowIDs.union(extraVisible)
        let visibleOwn = c.windows.filter { $0.owningApplication?.processID == pid && (forced.contains($0.windowID) || !chrome.contains($0.windowID)) }
        return (SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: visibleOwn), display)
    }

    private static func displayConfig(display: SCDisplay, sourceRect: CGRect?, scale: CGFloat, showCursor: Bool) -> SCStreamConfiguration {
        let full = CGRect(x: 0, y: 0, width: display.width, height: display.height)
        let rect = (sourceRect ?? full).intersection(full)
        let config = SCStreamConfiguration()
        if sourceRect != nil { config.sourceRect = rect }
        config.width = max(1, Int((rect.width * scale).rounded()))
        config.height = max(1, Int((rect.height * scale).rounded()))
        config.showsCursor = showCursor
        config.captureResolution = .best
        config.colorSpaceName = CGColorSpace.sRGB
        return config
    }

    func captureDisplay(_ displayID: CGDirectDisplayID, sourceRect: CGRect? = nil, showCursor: Bool? = nil) async throws -> CGImage {
        let c = try await shareableForScreenshot()
        let (filter, display) = try displayFilter(displayID, content: c)
        let config = Self.displayConfig(display: display, sourceRect: sourceRect, scale: CGFloat(filter.pointPixelScale),
                                        showCursor: showCursor ?? services.config.captureCursor)
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    @MainActor
    final class RegionCapturer {
        let filter: SCContentFilter
        let config: SCStreamConfiguration
        init(screenCapture: ScreenCapture, displayID: CGDirectDisplayID, rect: CGRect) async throws {
            let c = try await screenCapture.shareable()
            let (f, display) = try screenCapture.displayFilter(displayID, content: c)
            filter = f
            config = ScreenCapture.displayConfig(display: display, sourceRect: rect, scale: CGFloat(f.pointPixelScale), showCursor: false)
        }
        func capture() async throws -> CGImage {
            try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        }
    }

    func captureWindow(_ id: CGWindowID, shadow: Bool? = nil) async throws -> CGImage {
        let c = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        guard let w = c.windows.first(where: { $0.windowID == id }) else { throw CaptureError.noWindow }
        let filter = SCContentFilter(desktopIndependentWindow: w)
        let scale = CGFloat(filter.pointPixelScale)
        let config = SCStreamConfiguration()
        config.width = Int(filter.contentRect.width * scale)
        config.height = Int(filter.contentRect.height * scale)
        config.showsCursor = false
        config.captureResolution = .best
        config.ignoreShadowsSingleWindow = !(shadow ?? services.config.windowShadow)
        config.shouldBeOpaque = false
        config.colorSpaceName = CGColorSpace.sRGB
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    func onScreenWindows() -> [WindowInfo] {
        let pid = ProcessInfo.processInfo.processIdentifier
        let chrome = CaptureChrome.windowNumbers()
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let topLevel = Int(CGWindowLevelForKey(.dockWindow))
        var out: [WindowInfo] = []
        for d in list {
            guard let layer = d[kCGWindowLayer as String] as? Int, layer >= 0, layer < topLevel,
                  let ownerPID = d[kCGWindowOwnerPID as String] as? Int32,
                  let num = d[kCGWindowNumber as String] as? UInt32,
                  ownerPID != pid || !chrome.contains(num),
                  let bd = d[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bd), frame.width > 40, frame.height > 30 else { continue }
            if let alpha = d[kCGWindowAlpha as String] as? Double, alpha < 0.05 { continue }
            if let sharing = d[kCGWindowSharingState as String] as? Int, sharing == 0 { continue }
            if layer != 0, NSScreen.screens.contains(where: { s in
                let g = s.cgGlobalRect(fromLocal: CGRect(origin: .zero, size: s.frame.size))
                return frame.intersection(g).width >= g.width * 0.95 && frame.intersection(g).height >= g.height * 0.95
            }) { continue }
            out.append(WindowInfo(id: num, frame: frame,
                                  owner: d[kCGWindowOwnerName as String] as? String ?? "",
                                  title: d[kCGWindowName as String] as? String ?? ""))
        }
        return out
    }
}
