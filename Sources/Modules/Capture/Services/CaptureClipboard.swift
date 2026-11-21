import AppKit
import XCastKit

@MainActor
final class CaptureClipboard {
    private var activeProvider: ImagePasteProvider?
    private var providerChangeCount = 0

    func copy(_ img: CGImage) {
        let pb = NSPasteboard.general
        pb.clearContents()
        let provider = ImagePasteProvider(image: img)
        let item = NSPasteboardItem()
        item.setDataProvider(provider, forTypes: [.png, .tiff])
        pb.writeObjects([item])
        activeProvider = provider
        providerChangeCount = pb.changeCount
    }

    func resolvePromises() {
        let pb = NSPasteboard.general
        guard let p = activeProvider, pb.changeCount == providerChangeCount else { return }
        let rep = NSBitmapImageRep(cgImage: p.image)
        pb.clearContents()
        if let png = rep.representation(using: .png, properties: [:]) { pb.setData(png, forType: .png) }
        if let tiff = rep.tiffRepresentation { pb.setData(tiff, forType: .tiff) }
        activeProvider = nil
    }

    func copyFile(_ url: URL) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([url as NSURL])
    }

    func copyText(_ s: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(s, forType: .string)
    }

    func image() -> CGImage? {
        if let urls = NSPasteboard.general.readObjects(forClasses: [NSURL.self],
                                                       options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let u = urls.first, let img = ImageExport.load(u) { return img }
        return NSImage(pasteboard: NSPasteboard.general)?.cg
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

@MainActor
final class CaptureSound {
    private let isEnabled: () -> Bool
    private lazy var shutter: NSSound? = {
        let paths = [
            "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Screen Capture.aif",
            "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Grab.aif",
        ]
        for p in paths where FileManager.default.fileExists(atPath: p) {
            return NSSound(contentsOfFile: p, byReference: true)
        }
        return NSSound(named: "Pop")
    }()

    init(isEnabled: @escaping () -> Bool) {
        self.isEnabled = isEnabled
    }

    func capture() {
        guard isEnabled(), let s = shutter else { return }
        if s.isPlaying { s.stop() }
        s.play()
    }

    func pop() {
        guard isEnabled() else { return }
        NSSound(named: "Pop")?.play()
    }
}

@_silgen_name("_CGSDefaultConnection") private func _CGSDefaultConnection() -> Int32
@_silgen_name("CGSSetConnectionProperty")
private func CGSSetConnectionProperty(_ cid: Int32, _ target: Int32, _ key: CFString, _ value: CFTypeRef) -> Int32

enum BackgroundCursor {
    static func allow(_ on: Bool) {
        let cid = _CGSDefaultConnection()
        _ = CGSSetConnectionProperty(cid, cid, "SetsCursorInBackground" as CFString, on ? kCFBooleanTrue : kCFBooleanFalse)
    }
}
