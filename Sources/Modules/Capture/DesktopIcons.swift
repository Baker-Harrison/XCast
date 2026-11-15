import AppKit

/// Hides desktop icons by covering them with a window showing the wallpaper.
@MainActor
final class DesktopIcons {
    static let shared = DesktopIcons()
    private var windows: [NSWindow] = []
    private(set) var hidden = false
    private var temporary = false

    func toggle() {
        hidden ? show() : hide()
    }

    func hide() {
        guard windows.isEmpty else { hidden = true; return }
        let level = Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
        for s in NSScreen.screens {
            let w = NSWindow(contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.setFrame(s.frame, display: false)
            w.level = NSWindow.Level(rawValue: level)
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            w.ignoresMouseEvents = true
            w.hasShadow = false
            w.isReleasedWhenClosed = false
            // Decode the wallpaper directly at screen resolution (wallpapers are often 6K+) and let the GPU
            // aspect-fill it via layer contents, instead of a full decode plus a re-rendered copy.
            let v = NSView(frame: NSRect(origin: .zero, size: s.frame.size))
            v.wantsLayer = true
            v.layer?.contentsGravity = .resizeAspectFill
            v.layer?.masksToBounds = true
            if let u = NSWorkspace.shared.desktopImageURL(for: s) {
                v.layer?.contents = wallpaper(u, maxPixels: Int(max(s.frame.width, s.frame.height) * s.backingScaleFactor))
            }
            v.layer?.backgroundColor = (NSWorkspace.shared.desktopImageOptions(for: s)?[.fillColor] as? NSColor ?? .black).cgColor
            w.contentView = v
            w.orderFrontRegardless()
            windows.append(w)
            CaptureVisibleWindows.ids.insert(CGWindowID(w.windowNumber))
        }
        hidden = true
    }

    func show() {
        for w in windows {
            CaptureVisibleWindows.ids.remove(CGWindowID(w.windowNumber))
            w.orderOut(nil)
        }
        windows.removeAll()
        hidden = false
    }

    private func wallpaper(_ url: URL, maxPixels: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(src, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }

    /// Used when "hide desktop icons while capturing" is on.
    func hideTemporarilyIfNeeded() async -> Bool {
        guard Prefs.hideIconsWhileCapturing, !hidden else { return false }
        hide()
        temporary = true
        try? await Task.sleep(nanoseconds: 150_000_000)
        return true
    }

    func restoreTemporary() {
        guard temporary else { return }
        temporary = false
        show()
    }
}
