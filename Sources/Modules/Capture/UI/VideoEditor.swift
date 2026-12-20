import AppKit
import AVFoundation
import AVKit

@MainActor
final class VideoEditor {
    unowned let services: CaptureServices
    fileprivate(set) var windows: [VideoEditorWindow] = []
    init(services: CaptureServices) { self.services = services }
    func open(_ item: CaptureItem) {
        let w = VideoEditorWindow(services: services, item: item)
        windows.append(w); w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    }
    func closeAll() { windows.forEach { $0.close() } }
}

final class VideoEditorWindow: NSWindow, NSWindowDelegate {
    unowned let services: CaptureServices
    var item: CaptureItem
    let playerView = AVPlayerView(), player: AVPlayer
    private let muteBox = NSButton(checkboxWithTitle: "Mute audio", target: nil, action: nil), qualityPop = NSPopUpButton()
    private var copiedTempURL: URL?

    init(services: CaptureServices, item: CaptureItem) {
        self.services = services; self.item = item; player = AVPlayer(url: services.history.url(item))
        super.init(contentRect: NSRect(x: 0, y: 0, width: 900, height: 620), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        title = "Edit Video"; isReleasedWhenClosed = false; delegate = self
        playerView.player = player; playerView.controlsStyle = .floating; playerView.showsSharingServiceButton = true
        let trim = NSButton(title: "Trim", target: self, action: #selector(trimAction)); trim.bezelStyle = .rounded
        let gif = NSButton(title: "Export GIF", target: self, action: #selector(gifAction))
        let save = NSButton(title: "Save", target: self, action: #selector(saveAction)); save.keyEquivalent = "\r"
        let copy = NSButton(title: "Copy", target: self, action: #selector(copyAction))
        let reveal = NSButton(title: "Show in Finder", target: self, action: #selector(revealAction))
        qualityPop.addItems(withTitles: ["Original", "1080p", "720p", "480p"])
        let spacer = NSView(); spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let bar = NSStackView(views: [trim, muteBox, qualityPop, spacer, reveal, copy, gif, save])
        bar.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        let stack = NSStackView(views: [playerView, bar]); stack.orientation = .vertical; stack.spacing = 0
        playerView.setContentHuggingPriority(.defaultLow, for: .vertical)
        contentView = stack; center()
    }

    @objc private func trimAction() { if playerView.canBeginTrimming { playerView.beginTrimming { _ in } } }
    @objc private func revealAction() { services.reveal(item) }

    private var trimRange: CMTimeRange? {
        guard let it = player.currentItem else { return nil }
        let start = it.reversePlaybackEndTime.isValid ? it.reversePlaybackEndTime : .zero
        let end = it.forwardPlaybackEndTime.isValid ? it.forwardPlaybackEndTime : it.duration
        return end.isValid && end.isNumeric ? CMTimeRange(start: start, end: end) : nil
    }

    private var hasEdits: Bool {
        guard let it = player.currentItem else { return false }
        return it.reversePlaybackEndTime.isValid || it.forwardPlaybackEndTime.isValid || muteBox.state == .on || qualityPop.indexOfSelectedItem > 0
    }

    private func export() async throws -> URL {
        let src = services.history.url(item)
        guard hasEdits else { return src }
        let asset = AVURLAsset(url: src), comp = AVMutableComposition()
        let range: CMTimeRange
        if let tr = trimRange { range = tr } else { range = CMTimeRange(start: .zero, duration: try await asset.load(.duration)) }
        let types: [AVMediaType] = muteBox.state == .off ? [.video, .audio] : [.video]
        for type in types {
            for track in try await asset.loadTracks(withMediaType: type) {
                try comp.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid)?.insertTimeRange(range, of: track, at: .zero)
            }
        }
        let presets = [AVAssetExportPresetHighestQuality, AVAssetExportPreset1920x1080, AVAssetExportPreset1280x720, AVAssetExportPreset640x480]
        guard let ex = AVAssetExportSession(asset: comp, presetName: presets[qualityPop.indexOfSelectedItem]) else { throw CaptureError.failed("Export failed") }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        try await ex.export(to: out, as: .mp4)
        return out
    }

    @objc private func saveAction() {
        Task { @MainActor in
            do {
                let fm = FileManager.default, u = try await export(), src = services.history.url(item)
                if u != src { _ = try fm.replaceItemAt(src, withItemAt: u) }
                if let existing = item.savedURL {
                    try? fm.createDirectory(at: existing.deletingLastPathComponent(), withIntermediateDirectories: true)
                    let staging = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
                    try fm.copyItem(at: src, to: staging)
                    if fm.fileExists(atPath: existing.path) { _ = try fm.replaceItemAt(existing, withItemAt: staging) }
                    else { try fm.moveItem(at: staging, to: existing) }
                } else if let dest = services.exportCopy(of: item) { item.savedPath = dest.path }
                if let track = try? await AVURLAsset(url: src).loadTracks(withMediaType: .video).first, let size = try? await track.load(.naturalSize) {
                    item.width = Int(size.width); item.height = Int(size.height)
                }
                services.history.update(item); services.history.invalidateThumbnail(item); services.showHUD("Video saved"); close()
            } catch { services.coordinator.report(error) }
        }
    }

    @objc private func copyAction() {
        Task { @MainActor in
            do {
                let u = try await export()
                if u != services.history.url(item) { if let prev = copiedTempURL { try? FileManager.default.removeItem(at: prev) }; copiedTempURL = u }
                services.clipboard.copyFile(u); services.showHUD("Copied video")
            } catch { services.coordinator.report(error) }
        }
    }

    @objc private func gifAction() {
        Task { @MainActor in
            do {
                let gi = try await services.exportGIF(from: services.history.url(item), size: CGSize(width: item.width, height: item.height), range: trimRange, save: true)
                services.showHUD("GIF saved"); services.quickAccess.show(gi)
            } catch { services.coordinator.report(error) }
        }
    }

    func windowWillClose(_ notification: Notification) {
        player.pause()
        if let prev = copiedTempURL { try? FileManager.default.removeItem(at: prev); copiedTempURL = nil }
        services.videoEditor.windows.removeAll { $0 === self }
    }
}
