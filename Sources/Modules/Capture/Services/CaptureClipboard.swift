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

    func releaseMemory() {
        let pb = NSPasteboard.general
        guard let p = activeProvider else { return }
        if pb.changeCount != providerChangeCount {
            activeProvider = nil
            return
        }
        let image = p.image
        let count = providerChangeCount
        activeProvider = nil
        Task.detached(priority: .utility) {
            let png = ImageExport.data(image, format: .png)
            await MainActor.run {
                guard let png, NSPasteboard.general.changeCount == count else { return }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setData(png, forType: .png)
            }
        }
    }

    func resolvePromises() {
        let pb = NSPasteboard.general
        guard let p = activeProvider else { return }
        activeProvider = nil
        guard pb.changeCount == providerChangeCount else { return }
        if let png = ImageExport.data(p.image, format: .png) {
            pb.clearContents()
            pb.setData(png, forType: .png)
        }
    }

    func copyFile(_ url: URL) {
        activeProvider = nil
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([url as NSURL])
    }

    func copyText(_ s: String) {
        activeProvider = nil
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(s, forType: .string)
    }

    func image() -> CGImage? {
        if activeProvider != nil, NSPasteboard.general.changeCount != providerChangeCount { activeProvider = nil }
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
        if type == .png, let d = ImageExport.data(image, format: .png) { item.setData(d, forType: .png) }
        else if type == .tiff, let d = ImageExport.data(image, format: .tiff) { item.setData(d, forType: .tiff) }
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
        return paths.first(where: FileManager.default.fileExists(atPath:)).flatMap { NSSound(contentsOfFile: $0, byReference: true) }
            ?? NSSound(named: "Pop")
    }()

    init(isEnabled: @escaping () -> Bool) { self.isEnabled = isEnabled }

    func capture() {
        guard isEnabled(), let s = shutter else { return }
        if s.isPlaying { s.stop() }
        s.play()
    }

    func pop() {
        if isEnabled() { NSSound(named: "Pop")?.play() }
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
