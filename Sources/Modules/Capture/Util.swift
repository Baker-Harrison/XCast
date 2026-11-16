import AppKit
import ImageIO
import UniformTypeIdentifiers
import XCastKit

enum CaptureError: Error, LocalizedError, Sendable {
    case noDisplay, noWindow, failed(String)
    var errorDescription: String? {
        switch self {
        case .noDisplay: return "Display not found"
        case .noWindow: return "Window not found"
        case .failed(let s): return s
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
    static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    /// Local rect (top-left origin, relative to this screen) -> CG global (top-left origin of primary)
    func cgGlobalRect(fromLocal r: CGRect) -> CGRect {
        let topY = NSScreen.primaryHeight - frame.maxY
        return CGRect(x: frame.minX + r.minX, y: topY + r.minY, width: r.width, height: r.height)
    }
    func localRect(fromCGGlobal r: CGRect) -> CGRect {
        let topY = NSScreen.primaryHeight - frame.maxY
        return CGRect(x: r.minX - frame.minX, y: r.minY - topY, width: r.width, height: r.height)
    }
    /// Local rect (top-left origin) -> Cocoa global rect (bottom-left origin)
    func cocoaRect(fromLocal r: CGRect) -> CGRect {
        CGRect(x: frame.minX + r.minX, y: frame.maxY - r.maxY, width: r.width, height: r.height)
    }
    static func under(_ p: NSPoint = NSEvent.mouseLocation) -> NSScreen {
        screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main ?? screens[0]
    }
    static func with(displayID: CGDirectDisplayID) -> NSScreen? {
        screens.first { $0.displayID == displayID }
    }
}

func sRGB() -> CGColorSpace { CGColorSpace(name: CGColorSpace.sRGB)! }

func makeContext(width: Int, height: Int) -> CGContext? {
    CGContext(data: nil, width: max(1, width), height: max(1, height), bitsPerComponent: 8, bytesPerRow: 0,
              space: sRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
}

extension CGImage {
    var size: CGSize { CGSize(width: width, height: height) }
    func nsImage(scale: CGFloat = 1) -> NSImage {
        NSImage(cgImage: self, size: CGSize(width: CGFloat(width) / scale, height: CGFloat(height) / scale))
    }
    func resized(to s: CGSize) -> CGImage? {
        guard let ctx = makeContext(width: Int(s.width), height: Int(s.height)) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(self, in: CGRect(origin: .zero, size: s))
        return ctx.makeImage()
    }
    func flattened(_ color: CGColor = .white) -> CGImage {
        guard let ctx = makeContext(width: width, height: height) else { return self }
        ctx.setFillColor(color)
        ctx.fill(CGRect(origin: .zero, size: size))
        ctx.draw(self, in: CGRect(origin: .zero, size: size))
        return ctx.makeImage() ?? self
    }
}

extension NSImage {
    var cg: CGImage? {
        var r = CGRect(origin: .zero, size: size)
        return cgImage(forProposedRect: &r, context: nil, hints: nil)
    }
}

/// Draw an image into a context whose coordinate system is flipped (top-left origin).
func drawFlipped(_ ctx: CGContext, _ img: CGImage, in rect: CGRect) {
    ctx.saveGState()
    ctx.translateBy(x: rect.minX, y: rect.maxY)
    ctx.scaleBy(x: 1, y: -1)
    ctx.draw(img, in: CGRect(origin: .zero, size: rect.size))
    ctx.restoreGState()
}

enum ImageExport {
    static func data(_ img: CGImage, format: ImageFormat, quality: Double = Prefs.jpgQuality) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, format.utType.identifier as CFString, 1, nil) else { return nil }
        var props: [CFString: Any] = [:]
        var image = img
        if format == .jpg || format == .heic {
            props[kCGImageDestinationLossyCompressionQuality] = quality
            if format == .jpg { image = img.flattened() }
        }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    /// Streams the encoded image straight to disk (no full in-memory copy of the file), via a temp file
    /// in the same directory that is then atomically renamed into place.
    static func write(_ img: CGImage, to url: URL, format: ImageFormat, quality: Double = Prefs.jpgQuality) throws {
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
        guard let dest = CGImageDestinationCreateWithURL(tmp as CFURL, format.utType.identifier as CFString, 1, nil) else {
            throw CaptureError.failed("Could not encode image")
        }
        var props: [CFString: Any] = [:]
        var image = img
        if format == .jpg || format == .heic {
            props[kCGImageDestinationLossyCompressionQuality] = quality
            if format == .jpg { image = img.flattened() }
        }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: tmp)
            throw CaptureError.failed("Could not encode image")
        }
        _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
    }

    static func load(_ url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }
}

enum FileNamer {
    static func name(prefix: String = Prefs.filePrefix, suffix: String = "") -> String {
        let f = DateFormatter()
        // Fixed Gregorian digits whatever the user's calendar or locale, so names sort by date.
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "\(prefix) \(f.string(from: Date()))\(suffix)"
    }
    static func unique(dir: URL, base: String, ext: String) -> URL {
        var url = dir.appendingPathComponent(base).appendingPathExtension(ext)
        var i = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent("\(base) (\(i))").appendingPathExtension(ext)
            i += 1
        }
        return url
    }
}

@MainActor
enum Clipboard {
    /// Image data is promised, not encoded: PNG/TIFF are only produced if something actually pastes.
    static func copy(_ img: CGImage) {
        let pb = NSPasteboard.general
        pb.clearContents()
        let provider = ImagePasteProvider(image: img)
        let item = NSPasteboardItem()
        item.setDataProvider(provider, forTypes: [.png, .tiff])
        pb.writeObjects([item])
        activeProvider = provider
        providerChangeCount = pb.changeCount
    }

    private static var activeProvider: ImagePasteProvider?
    private static var providerChangeCount = 0

    /// Called at quit so a promised clipboard image survives the app exiting.
    static func resolvePromises() {
        let pb = NSPasteboard.general
        guard let p = activeProvider, pb.changeCount == providerChangeCount else { return }
        let rep = NSBitmapImageRep(cgImage: p.image)
        pb.clearContents()
        if let png = rep.representation(using: .png, properties: [:]) { pb.setData(png, forType: .png) }
        if let tiff = rep.tiffRepresentation { pb.setData(tiff, forType: .tiff) }
        activeProvider = nil
    }
    static func copyFile(_ url: URL) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([url as NSURL])
    }
    static func copyText(_ s: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(s, forType: .string)
    }
    static func image() -> CGImage? {
        // Local files only: a copied web link must never be downloaded on the main thread.
        if let urls = NSPasteboard.general.readObjects(forClasses: [NSURL.self],
                                                       options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let u = urls.first, let img = ImageExport.load(u) { return img }
        return NSImage(pasteboard: NSPasteboard.general)?.cg
    }
}

@MainActor
enum Sound {
    /// Loaded once and reused (previously re-read from disk on every capture).
    private static let shutter: NSSound? = {
        let paths = [
            "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Screen Capture.aif",
            "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Grab.aif",
        ]
        for p in paths where FileManager.default.fileExists(atPath: p) {
            return NSSound(contentsOfFile: p, byReference: true)
        }
        return NSSound(named: "Pop")
    }()

    static func capture() {
        guard Prefs.playSounds, let s = shutter else { return }
        if s.isPlaying { s.stop() }
        s.play()
    }
    static func pop() {
        guard Prefs.playSounds else { return }
        NSSound(named: "Pop")?.play()
    }
}

final class ImagePasteProvider: NSObject, NSPasteboardItemDataProvider {
    let image: CGImage
    init(image: CGImage) { self.image = image }
    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        let rep = NSBitmapImageRep(cgImage: image)
        if type == .png, let d = rep.representation(using: .png, properties: [:]) { item.setData(d, forType: .png) }
        if type == .tiff, let d = rep.tiffRepresentation { item.setData(d, forType: .tiff) }
    }
}

// MARK: - HUD toast

/// Confirmations use XCast's HUD so Capture looks like the rest of the app.
@MainActor
enum Toast {
    static func show(_ text: String, symbol: String = "checkmark.circle.fill", duration: Double = 1.6) {
        XCastHost.showHUD(text, symbol)
    }
}

// MARK: - Countdown

@MainActor
enum Countdown {
    /// Shows a big countdown number. Returns false if cancelled with Esc.
    static func run(seconds: Int, on screen: NSScreen = NSScreen.under()) async -> Bool {
        let size: CGFloat = 160
        let rect = NSRect(x: screen.frame.midX - size / 2, y: screen.frame.midY - size / 2, width: size, height: size)
        let p = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .screenSaver
        p.isOpaque = false
        p.backgroundColor = .clear
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        CaptureChrome.mark(p)
        let fx = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        fx.material = .hudWindow
        fx.state = .active
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 32
        fx.layer?.masksToBounds = true
        let label = NSTextField(labelWithString: "")
        label.font = .monospacedDigitSystemFont(ofSize: 84, weight: .bold)
        label.textColor = .white
        label.alignment = .center
        label.frame = NSRect(x: 0, y: 25, width: size, height: 110)
        fx.addSubview(label)
        p.contentView = fx
        p.orderFrontRegardless()

        var cancelled = false
        let monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { cancelled = true }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { cancelled = true; return nil }
            return e
        }
        for i in stride(from: seconds, to: 0, by: -1) {
            if cancelled { break }
            label.stringValue = "\(i)"
            Sound.pop()
            for _ in 0..<10 {
                if cancelled { break }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let local { NSEvent.removeMonitor(local) }
        p.orderOut(nil)
        try? await Task.sleep(nanoseconds: 80_000_000)
        return !cancelled
    }
}

/// Lets XCast set the cursor (the selection crosshair) while another app stays in front. The
/// selection overlay doesn't activate XCast, so the app being captured keeps its menus, hover
/// states and active look; without this, macOS would keep showing that app's arrow cursor.
/// Long-standing window-server connection property, used by screenshot and window tools.
@_silgen_name("_CGSDefaultConnection") private func _CGSDefaultConnection() -> Int32
@_silgen_name("CGSSetConnectionProperty")
private func CGSSetConnectionProperty(_ cid: Int32, _ target: Int32, _ key: CFString, _ value: CFTypeRef) -> Int32

enum BackgroundCursor {
    static func allow(_ on: Bool) {
        let cid = _CGSDefaultConnection()
        _ = CGSSetConnectionProperty(cid, cid, "SetsCursorInBackground" as CFString, on ? kCFBooleanTrue : kCFBooleanFalse)
    }
}

/// Windows of our own app that should still appear in screen captures (desktop icon cover, click/keystroke overlays, webcam).
@MainActor
enum CaptureVisibleWindows {
    static var ids: Set<CGWindowID> = []
}

func formatDuration(_ t: TimeInterval) -> String {
    let s = Int(t)
    return String(format: "%02d:%02d", s / 60, s % 60)
}
