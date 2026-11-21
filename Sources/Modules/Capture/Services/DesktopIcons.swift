import AppKit

@MainActor
final class DesktopIcons {
    unowned let services: CaptureServices
    private var windows: [NSWindow] = []
    private(set) var hidden = false
    private var temporary = false

    init(services: CaptureServices) {
        self.services = services
    }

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
            services.visibleWindowIDs.insert(CGWindowID(w.windowNumber))
        }
        hidden = true
    }

    func show() {
        for w in windows {
            services.visibleWindowIDs.remove(CGWindowID(w.windowNumber))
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

    func hideTemporarilyIfNeeded() async -> Bool {
        guard services.config.hideIconsWhileCapturing, !hidden else { return false }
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
