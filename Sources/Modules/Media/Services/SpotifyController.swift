import AppKit
import Combine
import Foundation
import XCastKit

@MainActor
public final class SpotifyController: ObservableObject {
    @Published public private(set) var snapshot: SpotifySnapshot?
    @Published public private(set) var now = Date()

    public let artwork = ArtworkCache()
    public let settingsStore: SettingsStore<MediaSettings>

    private let bridge: SpotifyBridging
    private let host: XCastHosting
    private let moduleID: String
    private var distributedObserver: NSObjectProtocol?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var settingsCancellable: AnyCancellable?
    private var liveTimer: Timer?
    private var syncCounter = 0
    private var liveDisplayCount = 0
    private var savedVolumeBeforeMute: Int?
    private var isStarted = false
    private var refreshTask: Task<Void, Never>?

    public var settings: MediaSettings { settingsStore.value }

    public init(bridge: SpotifyBridging, context: ModuleContext, moduleID: String = "media") {
        self.bridge = bridge
        self.host = context.host
        self.moduleID = moduleID
        self.settingsStore = SettingsStore(
            key: "media.settings",
            defaults: .defaults,
            preferences: context.preferences
        )
        self.settingsCancellable = settingsStore.changes.sink { [weak self] _ in
            self?.updateMenuBar()
        }
    }

    public func start() {
        guard !isStarted else { return }
        isStarted = true
        distributedObserver = MainThread.observe(
            Notification.Name("com.spotify.client.PlaybackStateChanged"),
            in: DistributedNotificationCenter.default()
        ) { [weak self] in
            self?.refreshNow()
        }
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspaceObservers.append(MainThread.observe(name, in: ws) { [weak self] in
                self?.refreshNow()
            })
        }
        refreshNow()
    }

    public func stop() {
        guard isStarted else { return }
        isStarted = false
        refreshTask?.cancel()
        refreshTask = nil
        liveTimer?.invalidate()
        liveTimer = nil
        liveDisplayCount = 0
        if let distributedObserver {
            DistributedNotificationCenter.default().removeObserver(distributedObserver)
            self.distributedObserver = nil
        }
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspaceObservers.removeAll()
        host.setMenuBarStatus(nil, for: moduleID)
    }

    public func beginLiveDisplay() {
        liveDisplayCount += 1
        refreshNow()
        guard liveTimer == nil else { return }
        syncCounter = 0
        liveTimer = MainThread.repeating(every: 0.5, tolerance: 0.1) { [weak self] in
            guard let self else { return }
            self.now = Date()
            self.syncCounter += 1
            if self.syncCounter >= 10 {
                self.syncCounter = 0
                self.refreshNow()
            }
        }
    }

    public func endLiveDisplay() {
        liveDisplayCount = max(0, liveDisplayCount - 1)
        if liveDisplayCount == 0 {
            liveTimer?.invalidate()
            liveTimer = nil
        }
    }

    public func refreshNow() {
        refreshTask?.cancel()
        let bridge = self.bridge
        refreshTask = Task { [weak self] in
            let next = await bridge.fetchSnapshot()
            guard !Task.isCancelled else { return }
            self?.apply(next)
        }
    }

    public func refresh() async {
        let next = await bridge.fetchSnapshot()
        apply(next)
    }

    public func playPause() {
        if var current = snapshot {
            let elapsed = current.interpolatedPosition(at: Date())
            current.position = elapsed
            current.capturedAt = Date()
            current.state = current.isPlaying ? .paused : .playing
            apply(current)
        }
        let bridge = self.bridge
        Task { [weak self] in
            await bridge.playPause()
            try? await Task.sleep(for: .milliseconds(160))
            await self?.refresh()
        }
    }

    public func nextTrack() {
        let bridge = self.bridge
        Task { [weak self] in
            await bridge.nextTrack()
            try? await Task.sleep(for: .milliseconds(220))
            await self?.refresh()
        }
    }

    public func previousTrack() {
        let bridge = self.bridge
        Task { [weak self] in
            await bridge.previousTrack()
            try? await Task.sleep(for: .milliseconds(220))
            await self?.refresh()
        }
    }

    public func seek(to seconds: Double) {
        let duration = snapshot?.duration ?? 0
        let clamped = duration > 0 ? min(max(seconds, 0), duration) : max(0, seconds)
        if var current = snapshot {
            current.position = clamped
            current.capturedAt = Date()
            apply(current)
        }
        let bridge = self.bridge
        Task { [weak self] in
            await bridge.setPosition(clamped)
            try? await Task.sleep(for: .milliseconds(140))
            await self?.refresh()
        }
    }

    public func seek(by delta: Double) {
        guard let current = snapshot else { return }
        let target = current.interpolatedPosition(at: Date()) + delta
        seek(to: target)
    }

    public func setVolume(_ volume: Int) {
        let clamped = min(max(volume, 0), 100)
        if clamped > 0 { savedVolumeBeforeMute = nil }
        if var current = snapshot {
            current.volume = clamped
            apply(current)
        }
        let bridge = self.bridge
        Task {
            await bridge.setVolume(clamped)
        }
    }

    public func adjustVolume(by delta: Int) {
        let base = snapshot?.volume ?? 50
        setVolume(base + delta)
    }

    @discardableResult
    public func toggleMute() -> Bool {
        let current = snapshot?.volume ?? 50
        if current > 0 {
            savedVolumeBeforeMute = current
            setVolume(0)
            return true
        }
        let restored = savedVolumeBeforeMute ?? 50
        savedVolumeBeforeMute = nil
        setVolume(restored)
        return false
    }

    @discardableResult
    public func toggleShuffle() -> Bool {
        let next = !(snapshot?.isShuffling ?? false)
        if var current = snapshot {
            current.isShuffling = next
            apply(current)
        }
        let bridge = self.bridge
        Task { [weak self] in
            await bridge.setShuffling(next)
            try? await Task.sleep(for: .milliseconds(150))
            await self?.refresh()
        }
        return next
    }

    @discardableResult
    public func toggleRepeat() -> Bool {
        let next = !(snapshot?.isRepeating ?? false)
        if var current = snapshot {
            current.isRepeating = next
            apply(current)
        }
        let bridge = self.bridge
        Task { [weak self] in
            await bridge.setRepeating(next)
            try? await Task.sleep(for: .milliseconds(150))
            await self?.refresh()
        }
        return next
    }

    public func openSpotify() {
        let bridge = self.bridge
        Task {
            await bridge.openSpotify()
        }
    }

    @discardableResult
    public func copyTrackLink() -> String? {
        guard let url = snapshot?.webURL?.absoluteString else { return nil }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url, forType: .string)
        return "Copied Spotify link"
    }

    public func releaseMemory() {
        artwork.releaseMemory()
    }

    private func apply(_ next: SpotifySnapshot?) {
        snapshot = next
        now = Date()
        artwork.load(next?.artworkURL)
        updateMenuBar()
    }

    private func updateMenuBar() {
        guard settings.showInMenuBar, let snapshot, snapshot.isPlaying, snapshot.hasTrack else {
            host.setMenuBarStatus(nil, for: moduleID)
            return
        }
        let label = Self.menuBarLabel(for: snapshot)
        host.setMenuBarStatus(MenuBarStatus(symbol: "music.note", text: label, importance: .activity), for: moduleID)
    }

    public static func menuBarLabel(for snapshot: SpotifySnapshot) -> String {
        let raw = snapshot.artist.isEmpty ? snapshot.trackName : "\(snapshot.trackName) — \(snapshot.artist)"
        guard raw.count > 28 else { return raw }
        return String(raw.prefix(27)) + "…"
    }
}
