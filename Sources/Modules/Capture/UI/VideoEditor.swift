import AppKit
import AVFoundation
import AVKit

@MainActor
final class VideoEditor {
    unowned let services: CaptureServices
    private(set) var windows: [VideoEditorWindow] = []

    init(services: CaptureServices) { self.services = services }

    func open(_ item: CaptureItem) {
        let w = VideoEditorWindow(services: services, item: item)
        windows.append(w)
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func closeAll() { windows.forEach { $0.close() } }
    fileprivate func remove(_ window: VideoEditorWindow) { windows.removeAll { $0 === window } }
}

final class VideoEditorWindow: NSWindow, NSWindowDelegate {
    unowned let services: CaptureServices
    var item: CaptureItem
    let playerView = AVPlayerView()
    let player: AVPlayer
    private let muteBox = NSButton(checkboxWithTitle: "Mute audio", target: nil, action: nil)
    private let qualityPop = NSPopUpButton()
    private var copiedTempURL: URL?

    init(services: CaptureServices, item: CaptureItem) {
        self.services = services
        self.item = item
        player = AVPlayer(url: services.history.url(item))
        super.init(contentRect: NSRect(x: 0, y: 0, width: 900, height: 620), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        title = "Edit Video"
        isReleasedWhenClosed = false
        delegate = self
        playerView.player = player
        playerView.controlsStyle = .floating
        playerView.showsSharingServiceButton = true

        let trim = NSButton(title: "Trim", target: self, action: #selector(trimAction))
        trim.bezelStyle = .rounded
        let gif = NSButton(title: "Export GIF", target: self, action: #selector(gifAction))
        let save = NSButton(title: "Save", target: self, action: #selector(saveAction))
        save.keyEquivalent = "\r"
        let copy = NSButton(title: "Copy", target: self, action: #selector(copyAction))
        let reveal = NSButton(title: "Show in Finder", target: self, action: #selector(revealAction))
        qualityPop.addItems(withTitles: ["Original", "1080p", "720p", "480p"])
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let bar = NSStackView(views: [trim, muteBox, qualityPop, spacer, reveal, copy, gif, save])
        bar.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        let stack = NSStackView(views: [playerView, bar])
        stack.orientation = .vertical
        stack.spacing = 0
        playerView.setContentHuggingPriority(.defaultLow, for: .vertical)
        contentView = stack
        center()
    }

    @objc func trimAction() {
        if playerView.canBeginTrimming { playerView.beginTrimming { _ in } }
    }

    private var trimRange: CMTimeRange? {
        guard let it = player.currentItem else { return nil }
        let start = it.reversePlaybackEndTime.isValid ? it.reversePlaybackEndTime : .zero
        let end = it.forwardPlaybackEndTime.isValid ? it.forwardPlaybackEndTime : it.duration
        guard end.isValid, end.isNumeric else { return nil }
        return CMTimeRange(start: start, end: end)
    }

    private var hasEdits: Bool {
        guard let it = player.currentItem else { return false }
        return it.reversePlaybackEndTime.isValid || it.forwardPlaybackEndTime.isValid || muteBox.state == .on || qualityPop.indexOfSelectedItem > 0
    }

    private func export() async throws -> URL {
        let src = services.history.url(item)
        guard hasEdits else { return src }
        let asset = AVURLAsset(url: src)
        let comp = AVMutableComposition()
        let fullDuration = try await asset.load(.duration)
        let range = trimRange ?? CMTimeRange(start: .zero, duration: fullDuration)
        for track in try await asset.loadTracks(withMediaType: .video) {
            try comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)?.insertTimeRange(range, of: track, at: .zero)
        }
        if muteBox.state == .off {
            for track in try await asset.loadTracks(withMediaType: .audio) {
                try comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)?.insertTimeRange(range, of: track, at: .zero)
            }
        }
        let presets = [AVAssetExportPresetHighestQuality, AVAssetExportPreset1920x1080, AVAssetExportPreset1280x720, AVAssetExportPreset640x480]
        guard let ex = AVAssetExportSession(asset: comp, presetName: presets[qualityPop.indexOfSelectedItem]) else { throw CaptureError.failed("Export failed") }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        try await ex.export(to: out, as: .mp4)
        return out
    }

    @objc func saveAction() {
        Task { @MainActor in
            do {
                let fm = FileManager.default
                let u = try await export()
                let src = services.history.url(item)
                if u != src {
                    _ = try fm.replaceItemAt(src, withItemAt: u)
                }
                let cfg = services.config
                let dest: URL
                if let existing = item.savedURL {
                    try? fm.createDirectory(at: existing.deletingLastPathComponent(), withIntermediateDirectories: true)
                    let staging = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
                    try fm.copyItem(at: src, to: staging)
                    if fm.fileExists(atPath: existing.path) {
                        _ = try fm.replaceItemAt(existing, withItemAt: staging)
                    } else {
                        try fm.moveItem(at: staging, to: existing)
                    }
                    dest = existing
                } else {
                    try? fm.createDirectory(at: cfg.saveDirectoryURL, withIntermediateDirectories: true)
                    dest = FileNamer.unique(dir: cfg.saveDirectoryURL, base: FileNamer.name(prefix: cfg.filePrefix), ext: "mp4")
                    try fm.copyItem(at: src, to: dest)
                }
                item.savedPath = dest.path
                if let track = try? await AVURLAsset(url: src).loadTracks(withMediaType: .video).first,
                   let size = try? await track.load(.naturalSize) {
                    item.width = Int(size.width)
                    item.height = Int(size.height)
                }
                services.history.update(item)
                services.history.invalidateThumbnail(item)
                services.showHUD("Video saved")
                close()
            } catch { services.coordinator.report(error) }
        }
    }

    @objc func copyAction() {
        Task { @MainActor in
            do {
                let u = try await export()
                if u != services.history.url(item) {
                    if let prev = copiedTempURL { try? FileManager.default.removeItem(at: prev) }
                    copiedTempURL = u
                }
                services.clipboard.copyFile(u)
                services.showHUD("Copied video")
            } catch { services.coordinator.report(error) }
        }
    }

    @objc func gifAction() {
        Task { @MainActor in
            services.showHUD("Creating GIF…", symbol: "hourglass")
            do {
                let cfg = services.config
                let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".gif")
                try await GIFMaker.convertIsolated(video: services.history.url(item), to: out, fps: cfg.clampedGifFPS, maxWidth: cfg.clampedGifMaxWidth, range: trimRange)
                let gifWidth = min(cfg.clampedGifMaxWidth, item.width)
                let gi = services.history.add(movie: out, kind: .gif, size: CGSize(width: gifWidth, height: gifWidth * item.height / max(1, item.width)))
                services.exportCopy(of: gi)
                services.showHUD("GIF saved")
                services.quickAccess.show(services.history.item(id: gi.id) ?? gi)
            } catch { services.coordinator.report(error) }
        }
    }

    @objc func revealAction() { services.reveal(item) }

    func windowWillClose(_ notification: Notification) {
        player.pause()
        if let prev = copiedTempURL { try? FileManager.default.removeItem(at: prev); copiedTempURL = nil }
        services.videoEditor.remove(self)
    }
}
