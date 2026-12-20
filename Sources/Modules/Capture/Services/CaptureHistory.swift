import AppKit
import AVFoundation
import SwiftUI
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
    private let historyDays: () -> Int, thumbCache = NSCache<NSUUID, NSImage>(), io = DispatchQueue(label: "xcast.capture.history.io", qos: .userInitiated)
    private var pending: [UUID: CGImage] = [:], thumbWaiters: [UUID: [(NSImage?) -> Void]] = [:], generating = Set<UUID>()
    nonisolated static let thumbMaxPixels = 480

    init(directory: URL, historyDays: @escaping () -> Int = { 30 }) {
        self.dir = directory; self.historyDays = historyDays
        thumbDir = dir.appendingPathComponent("thumbs", isDirectory: true)
        try? FileManager.default.createDirectory(at: thumbDir, withIntermediateDirectories: true)
        thumbCache.countLimit = 60
        if let d = try? Data(contentsOf: indexURL) {
            do { items = try JSONDecoder().decode([CaptureItem].self, from: d).filter { FileManager.default.fileExists(atPath: url($0).path) } }
            catch { CorruptFileQuarantine.quarantine(indexURL, reason: error) }
        }
        prune()
    }

    private var indexURL: URL { dir.appendingPathComponent("index.json") }
    func url(_ item: CaptureItem) -> URL { dir.appendingPathComponent(item.file) }
    private func thumbURL(_ id: UUID) -> URL { thumbDir.appendingPathComponent(id.uuidString + ".jpg") }
    func purgeCaches() { thumbCache.removeAllObjects() }
    func flushWrites() { io.sync {} }
    func item(id: UUID) -> CaptureItem? { items.first { $0.id == id } }
    func image(_ item: CaptureItem) -> CGImage? { pending[item.id] ?? ImageExport.load(url(item)) }
    func shareURL(_ item: CaptureItem) -> URL { item.savedURL.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } ?? url(item) }
    private func persist() { let snap = items; io.async { [indexURL] in if let d = try? JSONEncoder().encode(snap) { try? d.write(to: indexURL, options: .atomic) } } }

    @discardableResult
    func add(image: CGImage, scale: CGFloat, format: ImageFormat = .png, quality: Double = 0.9, saveTo: URL? = nil, onSaved: (@MainActor @Sendable (Bool) -> Void)? = nil) -> CaptureItem {
        let id = UUID(), item = CaptureItem(id: id, kind: .image, file: id.uuidString + "." + format.ext, savedPath: saveTo?.path, width: image.width, height: image.height, scale: Double(scale))
        pending[id] = image; items.insert(item, at: 0); persist()
        writeAndThumbnail(item: item, image: image, historyFmt: format, saveTo: saveTo, saveFmt: format, quality: quality, onSaved: onSaved)
        return item
    }

    @discardableResult
    func add(movie: URL, kind: CaptureItem.Kind, size: CGSize) throws -> CaptureItem {
        let file = UUID().uuidString + "." + movie.pathExtension
        try FileManager.default.moveItem(at: movie, to: dir.appendingPathComponent(file))
        let item = CaptureItem(kind: kind, file: file, width: Int(size.width), height: Int(size.height))
        items.insert(item, at: 0); persist(); return item
    }

    func update(_ item: CaptureItem) { if let i = items.firstIndex(where: { $0.id == item.id }) { items[i] = item; persist() } }

    func replaceImage(_ item: CaptureItem, with image: CGImage, saveTo: URL? = nil, format: ImageFormat? = nil, quality: Double = 0.9, onSaved: (@MainActor @Sendable (Bool) -> Void)? = nil) {
        let historyFmt = ImageFormat.from(url(item)), saveFmt = format ?? saveTo.map { ImageFormat.from($0, fallback: historyFmt) } ?? historyFmt
        pending[item.id] = image
        var updated = item; updated.width = image.width; updated.height = image.height; if let saveTo { updated.savedPath = saveTo.path }
        update(updated)
        writeAndThumbnail(item: updated, image: image, historyFmt: historyFmt, saveTo: saveTo, saveFmt: saveFmt, quality: quality, onSaved: onSaved)
    }

    private func writeAndThumbnail(item: CaptureItem, image: CGImage, historyFmt: ImageFormat, saveTo: URL?, saveFmt: ImageFormat, quality: Double, onSaved: (@MainActor @Sendable (Bool) -> Void)?) {
        let id = item.id, dest = url(item), tURL = thumbURL(id)
        io.async {
            var ok = (try? ImageExport.write(image, to: dest, format: historyFmt, quality: quality)) != nil
            if ok, let saveTo {
                try? FileManager.default.createDirectory(at: saveTo.deletingLastPathComponent(), withIntermediateDirectories: true)
                do {
                    if historyFmt == saveFmt {
                        try Data(contentsOf: dest, options: .mappedIfSafe).write(to: saveTo, options: .atomic)
                    } else {
                        try ImageExport.write(image, to: saveTo, format: saveFmt, quality: quality)
                    }
                } catch { ok = false }
            }
            let s = min(1, CGFloat(Self.thumbMaxPixels) / CGFloat(max(image.width, image.height)))
            let thumb = image.resized(to: CGSize(width: max(1, (CGFloat(image.width) * s).rounded()), height: max(1, (CGFloat(image.height) * s).rounded())))
            if let thumb, let td = ImageExport.data(thumb, format: .jpg, quality: 0.8) { try? td.write(to: tURL) }
            let saved = ok
            Task { @MainActor in
                let nsThumb = thumb?.nsImage()
                if self.pending[id] === image { if let nsThumb { self.thumbCache.setObject(nsThumb, forKey: id as NSUUID) }; self.pending[id] = nil }
                self.thumbWaiters.removeValue(forKey: id)?.forEach { $0(nsThumb ?? self.thumbCache.object(forKey: id as NSUUID)) }
                onSaved?(saved)
            }
        }
    }

    func writeImage(_ image: CGImage, to url: URL, format: ImageFormat, quality: Double = 0.9, onSaved: (@MainActor @Sendable (Bool) -> Void)? = nil) {
        io.async {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let ok = (try? ImageExport.write(image, to: url, format: format, quality: quality)) != nil
            Task { @MainActor in onSaved?(ok) }
        }
    }

    func delete(_ item: CaptureItem) { removeItems(sync: true) { $0.id == item.id } }
    func clear() { removeItems(sync: false) { _ in true } }
    func prune() { let d = historyDays(); guard d > 0 else { return }; let cut = Date().addingTimeInterval(-Double(d) * 86400); removeItems(sync: false) { $0.date < cut } }

    private func removeItems(sync: Bool, where match: (CaptureItem) -> Bool) {
        let removed = items.filter(match); guard !removed.isEmpty else { return }
        let ids = Set(removed.map(\.id)), urls = removed.flatMap { [url($0), thumbURL($0.id)] }
        var hadPending = false
        for id in ids { thumbCache.removeObject(forKey: id as NSUUID); if pending.removeValue(forKey: id) != nil { hadPending = true } }
        items.removeAll { ids.contains($0.id) }
        if sync { urls.forEach { try? FileManager.default.removeItem(at: $0) } }
        if !sync || hadPending { io.async { urls.forEach { try? FileManager.default.removeItem(at: $0) } } }
        persist()
    }

    func thumbnail(_ item: CaptureItem, ready: @escaping (NSImage?) -> Void) {
        if let t = thumbCache.object(forKey: item.id as NSUUID) { ready(t); return }
        thumbWaiters[item.id, default: []].append(ready)
        guard pending[item.id] == nil, generating.insert(item.id).inserted else { return }
        let id = item.id, kind = item.kind, source = url(item), tURL = thumbURL(id)
        Task.detached(priority: .utility) {
            let cg: CGImage?
            if let cached = ImageExport.load(tURL) { cg = cached }
            else {
                let g: CGImage?
                if kind == .video {
                    let gen = AVAssetImageGenerator(asset: AVURLAsset(url: source))
                    gen.appliesPreferredTrackTransform = true; gen.maximumSize = CGSize(width: Self.thumbMaxPixels, height: Self.thumbMaxPixels)
                    g = try? await gen.image(at: CMTime(seconds: 0.1, preferredTimescale: 600)).image
                } else { g = ImageExport.thumbnail(source, maxPixels: Self.thumbMaxPixels) }
                if let g, let td = ImageExport.data(g, format: .jpg, quality: 0.8) { try? td.write(to: tURL) }
                cg = g
            }
            await MainActor.run {
                self.generating.remove(id); let img = cg?.nsImage()
                if let img { self.thumbCache.setObject(img, forKey: id as NSUUID) }
                self.thumbWaiters.removeValue(forKey: id)?.forEach { $0(img) }
            }
        }
    }

    func invalidateThumbnail(_ item: CaptureItem) { thumbCache.removeObject(forKey: item.id as NSUUID); let u = thumbURL(item.id); io.async { try? FileManager.default.removeItem(at: u) } }
}
