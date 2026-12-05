import AppKit

@MainActor
final class DesktopIcons {
    unowned let services: CaptureServices
    private var windows: [NSWindow] = []
    private(set) var hidden = false
    private var temporary = false

    init(services: CaptureServices) { self.services = services }

    func toggle() { hidden ? show() : hide() }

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
            v.layer?.backgroundColor = (NSWorkspace.shared.desktopImageOptions(for: s)?[.fillColor] as? NSColor ?? .black).cgColor
            if let u = NSWorkspace.shared.desktopImageURL(for: s) {
                let maxPx = Int(max(s.frame.width, s.frame.height) * s.backingScaleFactor)
                Task.detached(priority: .userInitiated) {
                    let img = Self.wallpaper(u, maxPixels: maxPx)
                    await MainActor.run { [weak v] in v?.layer?.contents = img }
                }
            }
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

    private nonisolated static func wallpaper(_ url: URL, maxPixels: Int) -> CGImage? {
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
        try? await Task.sleep(for: .milliseconds(150))
        return true
    }

    func restoreTemporary() {
        guard temporary else { return }
        temporary = false
        show()
    }
}
