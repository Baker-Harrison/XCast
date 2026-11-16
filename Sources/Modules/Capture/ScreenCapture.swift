import AppKit
import ScreenCaptureKit
import XCastKit

struct WindowInfo: Sendable {
    let id: CGWindowID
    let frame: CGRect // CG global, top-left origin
    let owner: String
    let title: String
}

@MainActor
enum ScreenCapture {
    static func shareable() async throws -> SCShareableContent {
        try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    }

    /// A shareable-content query started ahead of time (when a selection begins), so the
    /// capture after mouse-up doesn't wait for the window server. Used once, by screenshots only.
    private static var prefetchStarted: Date?
    private static var prefetchTask: Task<Void, Never>?
    private static var prefetchedContent: SCShareableContent?

    static func prefetchShareable() {
        prefetchedContent = nil
        prefetchStarted = Date()
        prefetchTask = Task { prefetchedContent = try? await shareable() }
    }

    private static func shareableForScreenshot() async throws -> SCShareableContent {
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

    static func ownApps(_ c: SCShareableContent) -> [SCRunningApplication] {
        let pid = ProcessInfo.processInfo.processIdentifier
        return c.applications.filter { $0.processID == pid }
    }

    /// XCast's own windows that belong in a capture: all of them except the capture UI itself.
    static func visibleOwnWindows(_ c: SCShareableContent, extra: Set<CGWindowID> = []) -> [SCWindow] {
        let pid = ProcessInfo.processInfo.processIdentifier
        let chrome = CaptureChrome.windowNumbers()
        let forced = CaptureVisibleWindows.ids.union(extra)
        return c.windows.filter { w in
            guard w.owningApplication?.processID == pid else { return false }
            return forced.contains(w.windowID) || !chrome.contains(w.windowID)
        }
    }

    static func displayFilter(_ displayID: CGDirectDisplayID, content c: SCShareableContent, extraVisible: Set<CGWindowID> = []) throws -> (SCContentFilter, SCDisplay) {
        guard let display = c.displays.first(where: { $0.displayID == displayID }) ?? c.displays.first else { throw CaptureError.noDisplay }
        let filter = SCContentFilter(display: display, excludingApplications: ownApps(c), exceptingWindows: visibleOwnWindows(c, extra: extraVisible))
        return (filter, display)
    }

    /// Captures a display (or a region of it, in display-local points with top-left origin).
    static func captureDisplay(_ displayID: CGDirectDisplayID, sourceRect: CGRect? = nil, showCursor: Bool = Prefs.captureCursor) async throws -> CGImage {
        let c = try await shareableForScreenshot()
        let (filter, display) = try displayFilter(displayID, content: c)
        let scale = CGFloat(filter.pointPixelScale)
        let config = SCStreamConfiguration()
        let full = CGRect(x: 0, y: 0, width: display.width, height: display.height)
        let rect = (sourceRect ?? full).intersection(full)
        if sourceRect != nil { config.sourceRect = rect }
        config.width = max(1, Int((rect.width * scale).rounded()))
        config.height = max(1, Int((rect.height * scale).rounded()))
        config.showsCursor = showCursor
        config.captureResolution = .best
        config.colorSpaceName = CGColorSpace.sRGB
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// Repeatedly captures the same display region with a filter/configuration built once
    /// (avoids a SCShareableContent window-server query per frame).
    @MainActor
    final class RegionCapturer {
        let filter: SCContentFilter
        let config: SCStreamConfiguration
        init(displayID: CGDirectDisplayID, rect: CGRect) async throws {
            let c = try await ScreenCapture.shareable()
            let (f, display) = try ScreenCapture.displayFilter(displayID, content: c)
            let full = CGRect(x: 0, y: 0, width: display.width, height: display.height)
            let r = rect.intersection(full)
            let scale = CGFloat(f.pointPixelScale)
            let cfg = SCStreamConfiguration()
            cfg.sourceRect = r
            cfg.width = max(1, Int((r.width * scale).rounded()))
            cfg.height = max(1, Int((r.height * scale).rounded()))
            cfg.showsCursor = false
            cfg.captureResolution = .best
            cfg.colorSpaceName = CGColorSpace.sRGB
            filter = f
            config = cfg
        }
        func capture() async throws -> CGImage {
            try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        }
    }

    static func captureWindow(_ id: CGWindowID, shadow: Bool = Prefs.windowShadow) async throws -> CGImage {
        let c = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        guard let w = c.windows.first(where: { $0.windowID == id }) else { throw CaptureError.noWindow }
        let filter = SCContentFilter(desktopIndependentWindow: w)
        let scale = CGFloat(filter.pointPixelScale)
        let config = SCStreamConfiguration()
        config.width = Int(filter.contentRect.width * scale)
        config.height = Int(filter.contentRect.height * scale)
        config.showsCursor = false
        config.captureResolution = .best
        config.ignoreShadowsSingleWindow = !shadow
        config.shouldBeOpaque = false
        config.colorSpaceName = CGColorSpace.sRGB
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// On-screen normal windows, front to back. XCast's own windows count too, except its capture UI.
    static func onScreenWindows() -> [WindowInfo] {
        let pid = ProcessInfo.processInfo.processIdentifier
        let chrome = CaptureChrome.windowNumbers()
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        // Normal windows plus floating ones (picture in picture, always-on-top utilities, pinned
        // captures); the Dock, menu bar and system overlays sit at the Dock's level and above.
        let topLevel = Int(CGWindowLevelForKey(.dockWindow))
        var out: [WindowInfo] = []
        for d in list {
            guard let layer = d[kCGWindowLayer as String] as? Int, layer >= 0, layer < topLevel,
                  let ownerPID = d[kCGWindowOwnerPID as String] as? Int32,
                  let num = d[kCGWindowNumber as String] as? UInt32,
                  ownerPID != pid || !chrome.contains(num),
                  let bd = d[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bd),
                  frame.width > 40, frame.height > 30 else { continue }
            if let alpha = d[kCGWindowAlpha as String] as? Double, alpha < 0.05 { continue }
            // Windows that refuse to be captured would come out blank.
            if let sharing = d[kCGWindowSharingState as String] as? Int, sharing == 0 { continue }
            // A floating window covering a whole screen is an invisible helper (overlays, click
            // catchers), not something to pick.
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

    static func hasPermission() -> Bool { CGPreflightScreenCaptureAccess() }
    static func requestPermission() { CGRequestScreenCaptureAccess() }
}
