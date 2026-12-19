import AppKit
import AVFoundation
import SwiftUI
import Synchronization
import XCastCore
import XCastKit

struct CaptureItem: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable { case image, video, gif }
    var id: UUID = UUID(), date: Date = Date(), kind: Kind, file: String, savedPath: String? = nil
    var width: Int, height: Int, scale: Double = 2
    var savedURL: URL? { savedPath.map { URL(fileURLWithPath: $0) } }
}

@MainActor
final class History: ObservableObject {
    @Published private(set) var items: [CaptureItem] = []
    let dir: URL, thumbDir: URL
    private let historyDays: () -> Int
    private let thumbCache = NSCache<NSUUID, NSImage>()
    private var pending: [UUID: CGImage] = [:], thumbWaiters: [UUID: [(NSImage?) -> Void]] = [:], generating = Set<UUID>()
    private let io = DispatchQueue(label: "xcast.capture.history.io", qos: .userInitiated)
    nonisolated static let thumbMaxPixels = 480

    init(directory: URL, historyDays: @escaping () -> Int = { 30 }) {
        self.dir = directory; self.historyDays = historyDays
        thumbDir = dir.appendingPathComponent("thumbs", isDirectory: true)
        try? FileManager.default.createDirectory(at: thumbDir, withIntermediateDirectories: true)
        thumbCache.countLimit = 60
        load(); prune()
    }

    private var indexURL: URL { dir.appendingPathComponent("index.json") }
    func url(_ item: CaptureItem) -> URL { dir.appendingPathComponent(item.file) }
    private func thumbURL(_ id: UUID) -> URL { thumbDir.appendingPathComponent(id.uuidString + ".jpg") }
    func purgeCaches() { thumbCache.removeAllObjects() }
    func flushWrites() { io.sync {} }
    func item(id: UUID) -> CaptureItem? { items.first { $0.id == id } }
    func image(_ item: CaptureItem) -> CGImage? { pending[item.id] ?? ImageExport.load(url(item)) }

    func shareURL(_ item: CaptureItem) -> URL {
        if let s = item.savedURL, FileManager.default.fileExists(atPath: s.path) { return s }
        return url(item)
    }

    private func load() {
        guard let d = try? Data(contentsOf: indexURL) else { return }
        do { items = try JSONDecoder().decode([CaptureItem].self, from: d).filter { FileManager.default.fileExists(atPath: url($0).path) } }
        catch { CorruptFileQuarantine.quarantine(indexURL, reason: error) }
    }

    private func persist() {
        let snapshot = items
        io.async { [indexURL] in if let d = try? JSONEncoder().encode(snapshot) { try? d.write(to: indexURL, options: .atomic) } }
    }

    @discardableResult
    func add(image: CGImage, scale: CGFloat, format: ImageFormat = .png, quality: Double = 0.9, saveTo: URL? = nil,
             onSaved: (@MainActor @Sendable (Bool) -> Void)? = nil) -> CaptureItem {
        let id = UUID()
        var item = CaptureItem(id: id, kind: .image, file: id.uuidString + "." + format.ext, width: image.width, height: image.height, scale: Double(scale))
        item.savedPath = saveTo?.path
        pending[id] = image; items.insert(item, at: 0); persist()
        writeAndThumbnail(item: item, image: image, historyFmt: format, saveTo: saveTo, saveFmt: format, quality: quality, onSaved: onSaved)
        return item
    }

    @discardableResult
    func add(movie: URL, kind: CaptureItem.Kind, size: CGSize) -> CaptureItem {
        let file = UUID().uuidString + "." + movie.pathExtension
        try? FileManager.default.moveItem(at: movie, to: dir.appendingPathComponent(file))
        let item = CaptureItem(kind: kind, file: file, width: Int(size.width), height: Int(size.height))
        items.insert(item, at: 0); persist()
        return item
    }

    func update(_ item: CaptureItem) {
        if let i = items.firstIndex(where: { $0.id == item.id }) { items[i] = item; persist() }
    }

    func replaceImage(_ item: CaptureItem, with image: CGImage, saveTo: URL? = nil, format: ImageFormat? = nil,
                      quality: Double = 0.9, onSaved: (@MainActor @Sendable (Bool) -> Void)? = nil) {
        let dest = url(item)
        let historyFmt = ImageFormat(rawValue: dest.pathExtension.lowercased()) ?? .png
        let saveFmt = format ?? saveTo.flatMap { ImageFormat(rawValue: $0.pathExtension.lowercased()) } ?? historyFmt
        pending[item.id] = image
        var updated = item; updated.width = image.width; updated.height = image.height
        if let saveTo { updated.savedPath = saveTo.path }
        update(updated)
        writeAndThumbnail(item: updated, image: image, historyFmt: historyFmt, saveTo: saveTo, saveFmt: saveFmt, quality: quality, onSaved: onSaved)
    }

    private func writeAndThumbnail(item: CaptureItem, image: CGImage, historyFmt: ImageFormat, saveTo: URL?,
                                   saveFmt: ImageFormat, quality: Double, onSaved: (@MainActor @Sendable (Bool) -> Void)?) {
        let id = item.id, dest = url(item), tURL = thumbURL(id)
        io.async {
            var ok = false
            if (try? ImageExport.write(image, to: dest, format: historyFmt, quality: quality)) != nil {
                ok = true
                if let saveTo {
                    try? FileManager.default.createDirectory(at: saveTo.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if historyFmt == saveFmt { try? FileManager.default.removeItem(at: saveTo); ok = (try? FileManager.default.copyItem(at: dest, to: saveTo)) != nil }
                    else { ok = (try? ImageExport.write(image, to: saveTo, format: saveFmt, quality: quality)) != nil }
                }
            }
            let thumb = Self.makeThumbnail(image)
            if let thumb, let td = ImageExport.data(thumb, format: .jpg, quality: 0.8) { try? td.write(to: tURL) }
            let saved = ok
            Task { @MainActor in
                let nsThumb = thumb?.nsImage()
                if self.pending[id] === image {
                    if let nsThumb { self.thumbCache.setObject(nsThumb, forKey: id as NSUUID) }
                    self.pending[id] = nil
                }
                self.thumbWaiters.removeValue(forKey: id)?.forEach { $0(nsThumb ?? self.thumbCache.object(forKey: id as NSUUID)) }
                onSaved?(saved)
            }
        }
    }

    func writeImage(_ image: CGImage, to url: URL, format: ImageFormat, quality: Double = 0.9,
                    onSaved: (@MainActor @Sendable (Bool) -> Void)? = nil) {
        io.async {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let success = (try? ImageExport.write(image, to: url, format: format, quality: quality)) != nil
            Task { @MainActor in onSaved?(success) }
        }
    }

    func delete(_ item: CaptureItem) {
        let urls = [url(item), thumbURL(item.id)], hadPending = pending.removeValue(forKey: item.id) != nil
        items.removeAll { $0.id == item.id }; thumbCache.removeObject(forKey: item.id as NSUUID)
        urls.forEach { try? FileManager.default.removeItem(at: $0) }
        if hadPending { io.async { urls.forEach { try? FileManager.default.removeItem(at: $0) } } }
        persist()
    }

    func clear() {
        let urls = items.flatMap { [url($0), thumbURL($0.id)] }
        items.removeAll(); thumbCache.removeAllObjects(); pending.removeAll()
        io.async { urls.forEach { try? FileManager.default.removeItem(at: $0) } }
        persist()
    }

    func prune() {
        let days = historyDays()
        guard days > 0 else { return }
        let cutoff = Date().addingTimeInterval(-Double(days) * 86400)
        let expired = items.filter { $0.date < cutoff }
        guard !expired.isEmpty else { return }
        let expiredIDs = Set(expired.map(\.id)), urls = expired.flatMap { [url($0), thumbURL($0.id)] }
        items.removeAll { expiredIDs.contains($0.id) }
        for id in expiredIDs { thumbCache.removeObject(forKey: id as NSUUID); pending.removeValue(forKey: id) }
        io.async { urls.forEach { try? FileManager.default.removeItem(at: $0) } }
        persist()
    }

    nonisolated static func makeThumbnail(_ image: CGImage) -> CGImage? {
        let s = min(1, CGFloat(thumbMaxPixels) / CGFloat(max(image.width, image.height)))
        return image.resized(to: CGSize(width: max(1, (CGFloat(image.width) * s).rounded()), height: max(1, (CGFloat(image.height) * s).rounded())))
    }

    func thumbnail(_ item: CaptureItem) -> NSImage? {
        if let t = thumbCache.object(forKey: item.id as NSUUID) { return t }
        requestThumbnail(item); return nil
    }

    func thumbnail(_ item: CaptureItem, ready: @escaping (NSImage?) -> Void) {
        if let t = thumbCache.object(forKey: item.id as NSUUID) { ready(t); return }
        thumbWaiters[item.id, default: []].append(ready)
        requestThumbnail(item)
    }

    private func requestThumbnail(_ item: CaptureItem) {
        guard pending[item.id] == nil, generating.insert(item.id).inserted else { return }
        let id = item.id, kind = item.kind, source = url(item), tURL = thumbURL(item.id)
        DispatchQueue.global(qos: .utility).async {
            let cg = ImageExport.load(tURL) ?? {
                let g = Self.makeFileThumbnail(kind: kind, url: source)
                if let g, let td = ImageExport.data(g, format: .jpg, quality: 0.8) { try? td.write(to: tURL) }
                return g
            }()
            Task { @MainActor in
                self.generating.remove(id)
                let img = cg?.nsImage()
                if let img { self.thumbCache.setObject(img, forKey: id as NSUUID) }
                self.thumbWaiters.removeValue(forKey: id)?.forEach { $0(img) }
            }
        }
    }

    nonisolated private static func makeFileThumbnail(kind: CaptureItem.Kind, url: URL) -> CGImage? {
        switch kind {
        case .image, .gif:
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: thumbMaxPixels,
                kCGImageSourceCreateThumbnailWithTransform: true,
            ] as CFDictionary)
        case .video:
            let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            gen.appliesPreferredTrackTransform = true; gen.maximumSize = CGSize(width: thumbMaxPixels, height: thumbMaxPixels)
            let box = Mutex<CGImage?>(nil), done = DispatchSemaphore(value: 0)
            gen.generateCGImageAsynchronously(for: CMTime(seconds: 0.1, preferredTimescale: 600)) { image, _, _ in
                box.withLock { $0 = image }; done.signal()
            }
            _ = done.wait(timeout: .now() + 5)
            return box.withLock { $0 }
        }
    }

    func invalidateThumbnail(_ item: CaptureItem) {
        thumbCache.removeObject(forKey: item.id as NSUUID)
        let tURL = thumbURL(item.id)
        io.async { try? FileManager.default.removeItem(at: tURL) }
    }
}
