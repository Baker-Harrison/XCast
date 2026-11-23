import AppKit
import SwiftUI
import XCastKit

@MainActor
public final class MediaModule: XCastModule {
    public let id = "media"
    public let name = "Now Playing"
    public let summary = "Always-on Now Playing card and full-screen Spotify player with album art and playback controls."
    public let symbol = "music.note"
    public let color = spotifyGreen

    let context: ModuleContext
    public let controller: SpotifyController
    private var playerSession: SpotifyPlayerSession?
    private lazy var miniPlayer = SpotifyMiniPlayer(controller: controller) { [weak self] in
        self?.openPlayer()
    }

    public convenience init(context: ModuleContext) {
        self.init(context: context, bridge: AppleScriptSpotifyBridge())
    }

    public init(context: ModuleContext, bridge: SpotifyBridging) {
        self.context = context
        self.controller = SpotifyController(bridge: bridge, context: context, moduleID: "media")
    }

    public func start() {
        controller.start()
    }

    public func stop() {
        closePlayer()
        miniPlayer.hide()
        controller.stop()
    }

    public func releaseMemory() {
        controller.releaseMemory()
    }

    public func launcherHighlights() -> [ModuleCommand] {
        guard controller.settings.showNowPlayingHighlight else { return [] }
        return [nowPlayingCommand()]
    }

    public func commands() -> [ModuleCommand] { [] }

    public func results(for query: String) -> [ModuleCommand] {
        let lower = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return [] }
        let triggers = ["now playing", "spotify", "music", "media", "player"]
        let matchesTrigger = triggers.contains { $0.contains(lower) || lower.contains($0) }
        let matchesTrack = controller.snapshot.map {
            $0.trackName.lowercased().contains(lower) || $0.artist.lowercased().contains(lower)
        } ?? false
        guard matchesTrigger || matchesTrack else { return [] }
        return [nowPlayingCommand()]
    }

    public func menuItems() -> [NSMenuItem] {
        let title: String
        if let snapshot = controller.snapshot, snapshot.hasTrack {
            let prefix = snapshot.isPlaying ? "Pause" : "Play"
            title = "\(prefix): \(SpotifyController.menuBarLabel(for: snapshot))"
        } else {
            title = "Open Now Playing"
        }
        let item = NSMenuItem(title: title, action: #selector(MenuTarget.trigger), keyEquivalent: "")
        let target = MenuTarget { [weak self] in
            guard let self else { return }
            if self.controller.snapshot?.hasTrack == true {
                self.controller.playPause()
            } else {
                self.openPlayer()
            }
        }
        item.target = target
        item.representedObject = target
        return [item]
    }

    public func settingsView() -> AnyView? {
        AnyView(MediaSettingsView(controller: controller))
    }

    public func openPlayer() {
        miniPlayer.hide()
        controller.refreshNow()
        if let existing = playerSession, !existing.hosted.isClosed {
            context.host.presentEditor(existing.hosted)
            return
        }
        let session = SpotifyPlayerSession(
            controller: controller,
            host: context.host,
            openMiniPlayer: { [weak self] in
                self?.miniPlayer.show()
            },
            onClose: { [weak self] in
                self?.playerSession = nil
            }
        )
        playerSession = session
        context.host.presentEditor(session.hosted)
    }

    private func closePlayer() {
        guard let session = playerSession else { return }
        playerSession = nil
        context.host.dismissEditor(session.hosted)
    }

    private func nowPlayingCommand() -> ModuleCommand {
        let controller = self.controller
        let snapshot = controller.snapshot
        let isPlaying = snapshot?.isPlaying == true
        let title = snapshot?.hasTrack == true ? (snapshot?.trackName ?? "Now Playing") : "Now Playing"
        let subtitle = snapshot?.hasTrack == true ? snapshot?.subtitle : "Open Spotify to start listening"

        let extras: [ModuleAction] = [
            ModuleAction(
                isPlaying ? "Pause" : "Play",
                symbol: isPlaying ? "pause.fill" : "play.fill",
                keepsLauncherOpen: true,
                shortcut: .command("p")
            ) { [weak self] in
                guard let self else { return nil }
                let wasPlaying = self.controller.snapshot?.isPlaying == true
                self.controller.playPause()
                return wasPlaying ? "Paused" : "Playing"
            },
            ModuleAction(
                "Next Track",
                symbol: "forward.fill",
                keepsLauncherOpen: true,
                shortcut: .command("]")
            ) { [weak self] in
                self?.controller.nextTrack()
                return "Next track"
            },
            ModuleAction(
                "Previous Track",
                symbol: "backward.fill",
                keepsLauncherOpen: true,
                shortcut: .command("[")
            ) { [weak self] in
                self?.controller.previousTrack()
                return "Previous track"
            },
            ModuleAction("Pop Out Mini Player", symbol: "pip.enter") { [weak self] in
                self?.miniPlayer.show()
                return nil
            },
            ModuleAction("Open in Spotify", symbol: "arrow.up.forward.app") { [weak self] in
                self?.controller.openSpotify()
                return nil
            }
        ]

        return ModuleCommand(
            id: "now-playing",
            title: title,
            subtitle: subtitle,
            icon: .symbol(isPlaying ? "music.note" : "play.circle.fill", color),
            keywords: ["now playing", "spotify", "music", "media", "player", snapshot?.trackName ?? "", snapshot?.artist ?? ""],
            action: .runInLauncher { [weak self] in
                self?.openPlayer()
                return nil
            }
        )
        .accessory(isPlaying ? "Playing" : nil)
        .actionTitle("Open Player")
        .extraActions(extras)
        .card(id: "spotify-now-playing", height: 76) { [weak self] isSelected in
            AnyView(NowPlayingCardView(controller: controller, isSelected: isSelected) {
                self?.openPlayer()
            })
        }
    }
}

@MainActor
private final class MenuTarget: NSObject {
    private let run: @MainActor () -> Void
    init(_ run: @escaping @MainActor () -> Void) { self.run = run }
    @objc func trigger() { run() }
}
