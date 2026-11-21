import AppKit
import XCastCore
import XCastKit
import Synchronization
import AVFoundation
import SwiftUI

struct CaptureItem: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable { case image, video, gif }
    var id: UUID = UUID()
    var date: Date = Date()
    var kind: Kind
    var file: String
    var savedPath: String?
    var width: Int
    var height: Int
    var scale: Double = 2

    var savedURL: URL? { savedPath.map { URL(fileURLWithPath: $0) } }
}

@MainActor
final class History: ObservableObject {
    @Published private(set) var items: [CaptureItem] = []
    let dir: URL
    let thumbDir: URL
    private let historyDays: () -> Int
    private let thumbCache = NSCache<NSUUID, NSImage>()
    private var pending: [UUID: CGImage] = [:]
    private let io = DispatchQueue(label: "xcast.capture.history.io", qos: .userInitiated)
    nonisolated static let thumbMaxPixels = 480

    init(directory: URL, historyDays: @escaping () -> Int = { 30 }) {
        self.dir = directory
        self.historyDays = historyDays
        if let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
           directory.path.hasPrefix(appSupport.path) {
            Self.migrateLegacyFolder(from: appSupport.appendingPathComponent("XShot/History", isDirectory: true), to: directory)
        }
        thumbDir = dir.appendingPathComponent("thumbs", isDirectory: true)
        try? FileManager.default.createDirectory(at: thumbDir, withIntermediateDirectories: true)
        thumbCache.countLimit = 60
        load()
        prune()
    }

    private var indexURL: URL { dir.appendingPathComponent("index.json") }

    private static func migrateLegacyFolder(from old: URL, to new: URL) {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: new.path), fm.fileExists(atPath: old.path) else { return }
        try? fm.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.copyItem(at: old, to: new)
    }

    private func load() {
        guard let d = try? Data(contentsOf: indexURL) else { return }
        let list: [CaptureItem]
        do {
            list = try JSONDecoder().decode([CaptureItem].self, from: d)
        } catch {
            CorruptFileQuarantine.quarantine(indexURL, reason: error)
            return
        }
        items = list.filter { FileManager.default.fileExists(atPath: url($0).path) }
    }

    private func persist() {
        let snapshot = items
        io.async { [indexURL] in
            if let d = try? JSONEncoder().encode(snapshot) { try? d.write(to: indexURL, options: .atomic) }
        }
    }

    func url(_ item: CaptureItem) -> URL { dir.appendingPathComponent(item.file) }
    private func thumbURL(_ id: UUID) -> URL { thumbDir.appendingPathComponent(id.uuidString + ".jpg") }

    func purgeCaches() { thumbCache.removeAllObjects() }

    func flushWrites() { io.sync {} }

    func shareURL(_ item: CaptureItem) -> URL {
        flushWrites()
        if let s = item.savedURL, FileManager.default.fileExists(atPath: s.path) { return s }
        return url(item)
    }

    func item(id: UUID) -> CaptureItem? { items.first { $0.id == id } }

    @discardableResult
    func add(image: CGImage, scale: CGFloat, format: ImageFormat = .png, saveTo: URL? = nil,
             onSaved: (@MainActor @Sendable (Bool) -> Void)? = nil) -> CaptureItem {
        let id = UUID()
        let file = id.uuidString + "." + format.ext
        var item = CaptureItem(id: id, kind: .image, file: file, width: image.width, height: image.height, scale: Double(scale))
        item.savedPath = saveTo?.path
        pending[id] = image
        let dest = url(item), tURL = thumbURL(id)
        let added = item
        io.async {
            var ok = false
            if (try? ImageExport.write(image, to: dest, format: format)) != nil {
                ok = true
                if let saveTo {
                    try? FileManager.default.removeItem(at: saveTo)
                    ok = (try? FileManager.default.copyItem(at: dest, to: saveTo)) != nil
                }
            }
            let thumb = Self.makeThumbnail(image)
            if let thumb, let td = ImageExport.data(thumb, format: .jpg, quality: 0.8) { try? td.write(to: tURL) }
            let saved = ok
            Task { @MainActor in
                if self.pending[id] === image {
                    if let thumb { self.thumbCache.setObject(thumb.nsImage(), forKey: id as NSUUID) }
                    self.pending[id] = nil
                }
                self.objectWillChange.send()
                self.thumbWaiters.removeValue(forKey: id)?.forEach { $0(self.thumbnail(added)) }
                onSaved?(saved)
            }
        }
        insert(item)
        return item
    }

    @discardableResult
    func add(movie: URL, kind: CaptureItem.Kind, size: CGSize) -> CaptureItem {
        let file = UUID().uuidString + "." + movie.pathExtension
        let dest = dir.appendingPathComponent(file)
        try? FileManager.default.moveItem(at: movie, to: dest)
        let item = CaptureItem(kind: kind, file: file, width: Int(size.width), height: Int(size.height))
        insert(item)
        return item
    }

    private func insert(_ item: CaptureItem) {
        items.insert(item, at: 0)
        persist()
    }

    func update(_ item: CaptureItem) {
        if let i = items.firstIndex(where: { $0.id == item.id }) {
            items[i] = item
            persist()
        }
    }

    func replaceImage(_ item: CaptureItem, with image: CGImage, saveTo: URL? = nil, format: ImageFormat? = nil,
                      quality: Double = 0.9, onSaved: (@MainActor @Sendable (Bool) -> Void)? = nil) {
        let id = item.id
        let dest = url(item)
        let tURL = thumbURL(id)
        let historyFmt = ImageFormat(rawValue: dest.pathExtension.lowercased()) ?? .png
        let saveFmt = format ?? saveTo.flatMap { ImageFormat(rawValue: $0.pathExtension.lowercased()) } ?? historyFmt
        pending[id] = image
        var it = item
        it.width = image.width
        it.height = image.height
        if let saveTo { it.savedPath = saveTo.path }
        update(it)
        let updated = it
        io.async {
            var ok = false
            if (try? ImageExport.write(image, to: dest, format: historyFmt, quality: quality)) != nil {
                ok = true
                if let saveTo {
                    try? FileManager.default.createDirectory(at: saveTo.deletingLastPathComponent(), withIntermediateDirectories: true)
                    ok = (try? ImageExport.write(image, to: saveTo, format: saveFmt, quality: quality)) != nil
                }
            }
            let thumb = Self.makeThumbnail(image)
            if let thumb, let td = ImageExport.data(thumb, format: .jpg, quality: 0.8) { try? td.write(to: tURL) }
            let saved = ok
            Task { @MainActor in
                if self.pending[id] === image {
                    if let thumb { self.thumbCache.setObject(thumb.nsImage(), forKey: id as NSUUID) }
                    self.pending[id] = nil
                }
                self.objectWillChange.send()
                self.thumbWaiters.removeValue(forKey: id)?.forEach { $0(self.thumbnail(updated)) }
                onSaved?(saved)
            }
        }
    }

    func writeImage(_ image: CGImage, to url: URL, format: ImageFormat, quality: Double = 0.9) {
        io.async {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? ImageExport.write(image, to: url, format: format, quality: quality)
        }
    }

    func delete(_ item: CaptureItem) {
        flushWrites()
        try? FileManager.default.removeItem(at: url(item))
        try? FileManager.default.removeItem(at: thumbURL(item.id))
        items.removeAll { $0.id == item.id }
        thumbCache.removeObject(forKey: item.id as NSUUID)
        persist()
    }

    func clear() {
        flushWrites()
        for i in items {
            try? FileManager.default.removeItem(at: url(i))
            try? FileManager.default.removeItem(at: thumbURL(i.id))
        }
        items.removeAll()
        thumbCache.removeAllObjects()
        persist()
    }

    func prune() {
        let days = historyDays()
        guard days > 0 else { return }
        let cutoff = Date().addingTimeInterval(-Double(days) * 86400)
        for i in items where i.date < cutoff { delete(i) }
    }

    nonisolated static func makeThumbnail(_ image: CGImage) -> CGImage? {
        let m = CGFloat(thumbMaxPixels)
        let s = min(1, m / CGFloat(max(image.width, image.height)))
        return image.resized(to: CGSize(width: max(1, (CGFloat(image.width) * s).rounded()), height: max(1, (CGFloat(image.height) * s).rounded())))
    }

    func thumbnail(_ item: CaptureItem) -> NSImage? {
        if let t = thumbCache.object(forKey: item.id as NSUUID) { return t }
        if let t = ImageExport.load(thumbURL(item.id)) {
            let img = t.nsImage()
            thumbCache.setObject(img, forKey: item.id as NSUUID)
            return img
        }
        requestThumbnail(item)
        return nil
    }

    private var thumbWaiters: [UUID: [(NSImage?) -> Void]] = [:]
    private var generating = Set<UUID>()

    private func requestThumbnail(_ item: CaptureItem) {
        guard pending[item.id] == nil, generating.insert(item.id).inserted else { return }
        let id = item.id, kind = item.kind, source = url(item), tURL = thumbURL(item.id)
        DispatchQueue.global(qos: .utility).async {
            let cg = Self.makeFileThumbnail(kind: kind, url: source)
            if let cg, let td = ImageExport.data(cg, format: .jpg, quality: 0.8) { try? td.write(to: tURL) }
            Task { @MainActor in
                self.generating.remove(id)
                let img = cg?.nsImage()
                if let img {
                    self.thumbCache.setObject(img, forKey: id as NSUUID)
                    self.objectWillChange.send()
                }
                self.thumbWaiters.removeValue(forKey: id)?.forEach { $0(img) }
            }
        }
    }

    nonisolated private static func makeFileThumbnail(kind: CaptureItem.Kind, url: URL) -> CGImage? {
        switch kind {
        case .image, .gif:
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: thumbMaxPixels,
                kCGImageSourceCreateThumbnailWithTransform: true,
            ] as CFDictionary)
        case .video:
            let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: thumbMaxPixels, height: thumbMaxPixels)
            return firstFrame(gen)
        }
    }

    private final class FrameBox: Sendable {
        private let value = Mutex<CGImage?>(nil)
        var image: CGImage? {
            get { value.withLock { $0 } }
            set { value.withLock { $0 = newValue } }
        }
    }

    nonisolated private static func firstFrame(_ gen: AVAssetImageGenerator) -> CGImage? {
        let box = FrameBox()
        let done = DispatchSemaphore(value: 0)
        gen.generateCGImageAsynchronously(for: CMTime(seconds: 0.1, preferredTimescale: 600)) { image, _, _ in
            box.image = image
            done.signal()
        }
        _ = done.wait(timeout: .now() + 5)
        return box.image
    }

    func thumbnail(_ item: CaptureItem, ready: @escaping (NSImage?) -> Void) {
        if let t = thumbnail(item) { ready(t); return }
        thumbWaiters[item.id, default: []].append(ready)
    }

    func invalidateThumbnail(_ item: CaptureItem) {
        thumbCache.removeObject(forKey: item.id as NSUUID)
        try? FileManager.default.removeItem(at: thumbURL(item.id))
        objectWillChange.send()
    }

    func image(_ item: CaptureItem) -> CGImage? {
        if let p = pending[item.id] { return p }
        return ImageExport.load(url(item))
    }
}
