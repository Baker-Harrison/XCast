import AppKit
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
    static let shared = History()
    @Published private(set) var items: [CaptureItem] = []
    let dir: URL
    let thumbDir: URL
    /// Small decoded thumbnails only; bounded so long sessions can't grow memory.
    private let thumbCache = NSCache<NSUUID, NSImage>()
    /// Images whose files are still being encoded on `io`; served from memory until written.
    private var pending: [UUID: CGImage] = [:]
    private let io = DispatchQueue(label: "xcast.capture.history.io", qos: .userInitiated)
    nonisolated static let thumbMaxPixels = 480

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        if let o = ProcessInfo.processInfo.environment["XCAST_CAPTURE_HISTORY_DIR"] {
            dir = URL(fileURLWithPath: o, isDirectory: true)
        } else {
            dir = base.appendingPathComponent("XCast/Capture/History", isDirectory: true)
            Self.migrateLegacyFolder(from: base.appendingPathComponent("XShot/History", isDirectory: true), to: dir)
        }
        thumbDir = dir.appendingPathComponent("thumbs", isDirectory: true)
        try? FileManager.default.createDirectory(at: thumbDir, withIntermediateDirectories: true)
        thumbCache.countLimit = 120
        load()
        prune()
    }

    private var indexURL: URL { dir.appendingPathComponent("index.json") }

    /// Copies the standalone app's history once (the old folder is left alone).
    private static func migrateLegacyFolder(from old: URL, to new: URL) {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: new.path), fm.fileExists(atPath: old.path) else { return }
        try? fm.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.copyItem(at: old, to: new)
    }

    private func load() {
        guard let d = try? Data(contentsOf: indexURL),
              let list = try? JSONDecoder().decode([CaptureItem].self, from: d) else { return }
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

    /// Blocks until queued file writes have landed (only matters within ~100 ms of a capture).
    func flushWrites() { io.sync {} }

    /// Best file to share for an item (user-saved copy if present).
    func shareURL(_ item: CaptureItem) -> URL {
        flushWrites()
        if let s = item.savedURL, FileManager.default.fileExists(atPath: s.path) { return s }
        return url(item)
    }

    func item(id: UUID) -> CaptureItem? { items.first { $0.id == id } }

    /// Adds an image. Encoding happens once, off the main thread, in `format`; if `saveTo` is given the
    /// encoded file is cloned there (APFS clone: no second encode, no extra disk space).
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
                if let thumb { self.thumbCache.setObject(thumb.nsImage(), forKey: id as NSUUID) }
                self.pending[id] = nil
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

    func replaceImage(_ item: CaptureItem, with image: CGImage) {
        flushWrites()
        let fmt = ImageFormat(rawValue: url(item).pathExtension.lowercased()) ?? .png
        try? ImageExport.write(image, to: url(item), format: fmt)
        if let t = Self.makeThumbnail(image) {
            thumbCache.setObject(t.nsImage(), forKey: item.id as NSUUID)
            if let td = ImageExport.data(t, format: .jpg, quality: 0.8) { try? td.write(to: thumbURL(item.id)) }
        }
        var it = item
        it.width = image.width
        it.height = image.height
        update(it)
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
        let days = Prefs.historyDays
        guard days > 0 else { return }
        let cutoff = Date().addingTimeInterval(-Double(days) * 86400)
        for i in items where i.date < cutoff { delete(i) }
    }

    nonisolated static func makeThumbnail(_ image: CGImage) -> CGImage? {
        let m = CGFloat(thumbMaxPixels)
        let s = min(1, m / CGFloat(max(image.width, image.height)))
        return image.resized(to: CGSize(width: max(1, (CGFloat(image.width) * s).rounded()), height: max(1, (CGFloat(image.height) * s).rounded())))
    }

    /// Small thumbnail from memory or the thumbnail file. When neither exists yet it's generated in the
    /// background (never on the main thread: a recording's first frame can take a while) and
    /// `objectWillChange` fires once it's ready, so views showing it update.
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
        // A capture still being encoded gets its thumbnail from `add` when the encode finishes.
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

    /// A video's first frame, waited for on the calling (background) thread.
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

    /// Delivers the thumbnail now if available, otherwise as soon as it has been made.
    func thumbnail(_ item: CaptureItem, ready: @escaping (NSImage?) -> Void) {
        if let t = thumbnail(item) { ready(t); return }
        thumbWaiters[item.id, default: []].append(ready)
    }

    /// Forgets an item's thumbnail after its file changed, so the next one is made from the new file.
    func invalidateThumbnail(_ item: CaptureItem) {
        thumbCache.removeObject(forKey: item.id as NSUUID)
        try? FileManager.default.removeItem(at: thumbURL(item.id))
        objectWillChange.send()
    }

    func purgeMemoryCaches() { thumbCache.removeAllObjects() }

    func image(_ item: CaptureItem) -> CGImage? {
        if let p = pending[item.id] { return p }
        return ImageExport.load(url(item))
    }
}

// MARK: - History window

@MainActor
final class HistoryWindow {
    static var window: NSWindow?
    private static var closeObserver: NSObjectProtocol?

    static func show() {
        if let w = window {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 600),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = "Capture History"
        w.isReleasedWhenClosed = false
        closeObserver = MainThread.observe(NSWindow.willCloseNotification, object: w) {
            HistoryWindow.window?.contentView = nil
            HistoryWindow.window = nil
            if let token = HistoryWindow.closeObserver { NotificationCenter.default.removeObserver(token) }
            HistoryWindow.closeObserver = nil
        }
        w.contentView = NSHostingView(rootView: HistoryView(history: History.shared))
        w.center()
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = w
    }
}

struct HistoryView: View {
    @ObservedObject var history: History
    @State private var filter = 0
    private let cols = [GridItem(.adaptive(minimum: 190, maximum: 260), spacing: 14)]

    var filtered: [CaptureItem] {
        switch filter {
        case 1: return history.items.filter { $0.kind == .image }
        case 2: return history.items.filter { $0.kind != .image }
        default: return history.items
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $filter) {
                    Text("All").tag(0)
                    Text("Screenshots").tag(1)
                    Text("Recordings").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(width: 300)
                Spacer()
                Text("\(filtered.count) items").foregroundStyle(.secondary)
                Button("Open Folder") { NSWorkspace.shared.open(history.dir) }
                Button("Clear All", role: .destructive) { history.clear() }
            }
            .padding(.horizontal, 16)
            .padding(.top, 34)
            .padding(.bottom, 10)
            Divider()
            if filtered.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle.angled").font(.system(size: 40)).foregroundStyle(.secondary)
                    Text("No captures yet").foregroundStyle(.secondary)
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: cols, spacing: 14) {
                        ForEach(filtered) { item in
                            HistoryCell(item: item, history: history)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .frame(minWidth: 520, minHeight: 360)
    }
}

struct HistoryCell: View {
    let item: CaptureItem
    @ObservedObject var history: History
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.12))
                if let t = history.thumbnail(item) {
                    Image(nsImage: t).resizable().aspectRatio(contentMode: .fit).padding(6)
                }
                if item.kind != .image {
                    Text(item.kind == .gif ? "GIF" : "VIDEO")
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.black.opacity(0.7)).foregroundStyle(.white)
                        .clipShape(Capsule()).padding(8)
                }
            }
            .frame(height: 140)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(hover ? Color.accentColor : .clear, lineWidth: 2))
            Text(item.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
        }
        .onHover { hover = $0 }
        .onTapGesture(count: 2) { open() }
        .onDrag { NSItemProvider(contentsOf: history.shareURL(item)) ?? NSItemProvider() }
        .contextMenu {
            Button("Open") { open() }
            if item.kind == .image {
                Button("Annotate") { if let img = history.image(item) { Annotator.open(image: img, item: item) } }
                Button("Copy") { if let img = history.image(item) { Clipboard.copy(img); Toast.show("Copied") } }
                Button("Pin to Screen") { if let img = history.image(item) { PinWindow.pin(img, scale: CGFloat(item.scale)) } }
            } else {
                Button("Copy File") { Clipboard.copyFile(history.shareURL(item)); Toast.show("Copied") }
                if item.kind == .video { Button("Edit Video") { VideoEditor.open(item) } }
            }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([history.shareURL(item)]) }
            Divider()
            Button("Delete", role: .destructive) { history.delete(item) }
        }
    }

    func open() {
        if item.kind == .image, let img = history.image(item) {
            Annotator.open(image: img, item: item)
        } else if item.kind == .video {
            VideoEditor.open(item)
        } else {
            NSWorkspace.shared.open(history.shareURL(item))
        }
    }
}
