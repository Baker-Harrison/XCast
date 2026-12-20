import AppKit
import Combine
import Foundation
import XCastKit

@MainActor
public final class PlaybackClock: ObservableObject {
    @Published public var now = Date()
}

@MainActor
public final class SpotifyController: ObservableObject {
    @Published public private(set) var snapshot: SpotifySnapshot?

    public let clock = PlaybackClock()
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
    private var generation = 0
    private var refreshTask: Task<Void, Never>?
    private var volumeTask: Task<Void, Never>?
    private var pendingVolume: Int?
    private var lastVolumeSentAt = Date.distantPast

    public var settings: MediaSettings { settingsStore.value }

    public init(bridge: SpotifyBridging, context: ModuleContext, moduleID: String = "media") {
        self.bridge = bridge
        self.host = context.host
        self.moduleID = moduleID
        self.settingsStore = SettingsStore(key: "media.settings", defaults: .defaults, preferences: context.preferences)
        self.settingsCancellable = settingsStore.changes.sink { [weak self] _ in self?.updateMenuBar() }
    }

    public func start() {
        guard !isStarted else { return }
        isStarted = true
        distributedObserver = MainThread.observe(
            Notification.Name("com.spotify.client.PlaybackStateChanged"),
            in: DistributedNotificationCenter.default()
        ) { [weak self] in self?.refreshNow() }
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspaceObservers.append(MainThread.observe(
                name, in: ws,
                extract: { ($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier }
            ) { [weak self] bundleID in
                if bundleID == AppleScriptSpotifyBridge.bundleIdentifier { self?.refreshNow() }
            })
        }
        refreshNow()
    }

    public func stop() {
        guard isStarted else { return }
        isStarted = false
        generation += 1
        snapshot = nil
        artwork.load(nil)
        refreshTask?.cancel(); refreshTask = nil
        volumeTask?.cancel(); volumeTask = nil
        liveTimer?.invalidate(); liveTimer = nil
        liveDisplayCount = 0
        if let distributedObserver {
            DistributedNotificationCenter.default().removeObserver(distributedObserver)
            self.distributedObserver = nil
        }
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspaceObservers.removeAll()
        host.setMenuBarStatus(nil, for: moduleID)
    }

    public func beginLiveDisplay() { liveDisplayCount += 1; refreshNow(); syncLiveTimer() }
    public func endLiveDisplay() { liveDisplayCount = max(0, liveDisplayCount - 1); syncLiveTimer() }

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
        let token = generation
        let next = await bridge.fetchSnapshot()
        guard token == generation, !Task.isCancelled else { return }
        apply(next)
    }

    public func playPause() {
        if var current = snapshot {
            current.position = current.interpolatedPosition(at: Date())
            current.capturedAt = Date()
            current.state = current.isPlaying ? .paused : .playing
            apply(current)
        }
        performAndRefresh(delayMs: 160) { await $0.playPause() }
    }

    public func nextTrack() { performAndRefresh(delayMs: 220) { await $0.nextTrack() } }
    public func previousTrack() { performAndRefresh(delayMs: 220) { await $0.previousTrack() } }

    public func seek(to seconds: Double) {
        let duration = snapshot?.duration ?? 0
        let clamped = duration > 0 ? min(max(seconds, 0), duration) : max(0, seconds)
        if var current = snapshot {
            current.position = clamped
            current.capturedAt = Date()
            apply(current)
        }
        performAndRefresh(delayMs: 140) { await $0.setPosition(clamped) }
    }

    public func setVolume(_ volume: Int, immediate: Bool = true) {
        let clamped = min(max(volume, 0), 100)
        if clamped > 0 { savedVolumeBeforeMute = nil }
        if var current = snapshot { current.volume = clamped; apply(current) }
        let bridge = self.bridge
        let elapsed = Date().timeIntervalSince(lastVolumeSentAt)
        if immediate || elapsed >= 0.1 {
            volumeTask?.cancel(); volumeTask = nil; pendingVolume = nil
            lastVolumeSentAt = Date()
            Task { await bridge.setVolume(clamped) }
            return
        }
        pendingVolume = clamped
        guard volumeTask == nil else { return }
        let waitMs = max(10, Int(((0.1 - elapsed) * 1000).rounded()))
        volumeTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(waitMs))
            guard !Task.isCancelled, let self, let value = self.pendingVolume else { return }
            self.pendingVolume = nil; self.volumeTask = nil; self.lastVolumeSentAt = Date()
            await bridge.setVolume(value)
        }
    }

    @discardableResult
    public func toggleMute() -> Bool {
        let current = snapshot?.volume ?? 50
        if current > 0 { savedVolumeBeforeMute = current; setVolume(0); return true }
        let restored = savedVolumeBeforeMute ?? 50
        savedVolumeBeforeMute = nil
        setVolume(restored)
        return false
    }

    @discardableResult
    public func toggleShuffle() -> Bool {
        let next = !(snapshot?.isShuffling ?? false)
        if var current = snapshot { current.isShuffling = next; apply(current) }
        performAndRefresh(delayMs: 150) { await $0.setShuffling(next) }
        return next
    }

    @discardableResult
    public func toggleRepeat() -> Bool {
        let next = !(snapshot?.isRepeating ?? false)
        if var current = snapshot { current.isRepeating = next; apply(current) }
        performAndRefresh(delayMs: 150) { await $0.setRepeating(next) }
        return next
    }

    public func openSpotify() { let bridge = self.bridge; Task { await bridge.openSpotify() } }
    public func releaseMemory() { artwork.releaseMemory() }

    private func performAndRefresh(delayMs: Int, _ action: @escaping @Sendable (SpotifyBridging) async -> Void) {
        let bridge = self.bridge
        let token = generation
        Task { [weak self] in
            guard self?.generation == token else { return }
            await action(bridge)
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard self?.generation == token else { return }
            await self?.refresh()
        }
    }

    private func syncLiveTimer() {
        guard liveDisplayCount > 0 && snapshot?.isPlaying == true else {
            liveTimer?.invalidate(); liveTimer = nil; return
        }
        guard liveTimer == nil else { return }
        syncCounter = 0
        liveTimer = MainThread.repeating(every: 0.5, tolerance: 0.1) { [weak self] in
            guard let self else { return }
            self.clock.now = Date()
            self.syncCounter += 1
            if self.syncCounter >= 10 { self.syncCounter = 0; self.refreshNow() }
        }
    }

    private func apply(_ next: SpotifySnapshot?) {
        snapshot = next
        clock.now = Date()
        artwork.load(next?.artworkURL)
        updateMenuBar()
        syncLiveTimer()
    }

    private func updateMenuBar() {
        guard settings.showInMenuBar, let snapshot, snapshot.isPlaying, snapshot.hasTrack else {
            host.setMenuBarStatus(nil, for: moduleID); return
        }
        host.setMenuBarStatus(MenuBarStatus(symbol: "music.note", text: Self.menuBarLabel(for: snapshot), importance: .activity), for: moduleID)
    }

    public static func menuBarLabel(for snapshot: SpotifySnapshot) -> String {
        let raw = snapshot.artist.isEmpty ? snapshot.trackName : "\(snapshot.trackName) — \(snapshot.artist)"
        return raw.count > 28 ? String(raw.prefix(27)) + "…" : raw
    }
}
